(() => {
  const box = document.querySelector('.agent-builder');
  const status = document.getElementById('build-feedback');
  const toggles = [...box.querySelectorAll('button[aria-controls]')];
  const copies = [...box.querySelectorAll('button[data-copy]')];
  let finish,
    ticket = 0;
  function reset() {
    ticket++;
    clearTimeout(finish);
    for (const button of copies) {
      button.classList.remove('done');
      button.querySelector('span').textContent = 'Copy';
    }
    status.textContent = '';
    status.classList.remove('manual');
  }
  function show(id) {
    for (const toggle of toggles) {
      const target = toggle.getAttribute('aria-controls');
      const open = target === id;
      toggle.setAttribute('aria-expanded', String(open));
      document.getElementById(target).hidden = !open;
    }
  }
  for (const toggle of toggles) {
    toggle.addEventListener('click', () => {
      reset();
      show(toggle.getAttribute('aria-expanded') === 'true' ? null : toggle.getAttribute('aria-controls'));
    });
  }
  box.addEventListener('keydown', (event) => {
    const active = toggles.find((t) => t.getAttribute('aria-expanded') === 'true');
    if (event.key === 'Escape' && active) {
      reset();
      show(null);
      active.focus();
    }
  });
  for (const button of copies) {
    button.addEventListener('click', async () => {
      reset();
      const job = ticket;
      const payload = document.getElementById(button.dataset.copy);
      const prompt = payload.id === 'agent-prompt';
      try {
        await navigator.clipboard.writeText(payload.textContent);
        if (job !== ticket) return;
        button.classList.add('done');
        button.querySelector('span').textContent = 'Copied';
        status.textContent = prompt
          ? 'Full prompt copied. Paste it into your AI assistant.'
          : 'Commands copied. Paste them into Terminal.';
        finish = setTimeout(reset, 2400);
      } catch {
        if (job !== ticket) return;
        if (prompt) show('prompt-panel');
        payload.focus({ preventScroll: true });
        const range = document.createRange(),
          selection = window.getSelection();
        range.selectNodeContents(payload);
        selection.removeAllRanges();
        selection.addRange(range);
        status.classList.add('manual');
        status.textContent = 'Text selected. Press ⌘C or choose Copy.';
        payload.scrollIntoView({ block: 'nearest' });
      }
    });
  }
})();
