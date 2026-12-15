// Keep full document navigation and native history. Only the underline travels.
(() => {
  const links = document.querySelector('.page-links');
  const current = links.querySelector('[aria-current="page"]');
  const marker = current.querySelector('.nav-indicator');
  const pages = Array.from(links.querySelectorAll('a'));
  const storageKey = 'glacier.nav.origin';
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  let slide;
  function animateFromPrevious() {
    slide?.cancel();
    let previous;
    try {
      previous = JSON.parse(sessionStorage.getItem(storageKey));
      sessionStorage.removeItem(storageKey);
    } catch {
      return;
    }
    if (!previous || reduce.matches || Date.now() - previous.at > 6000) return;
    const origin = pages.find((a) => a.pathname === previous.path);
    if (!origin || origin === current || !marker.animate) return;
    const src = origin.getBoundingClientRect();
    const dest = current.getBoundingClientRect();
    if (!src.width || !dest.width || dest.bottom < 0) return;
    const from = 'translateX(' + (src.left - dest.left) + 'px) scaleX(' + src.width / dest.width + ')';
    slide = marker.animate([{ transform: from }, { transform: 'translateX(0) scaleX(1)' }], {
      duration: 350,
      easing: 'cubic-bezier(.22,.74,.18,1)',
    });
  }
  window.addEventListener('pagehide', () => {
    slide?.cancel();
    try {
      sessionStorage.setItem(storageKey, JSON.stringify({ path: current.pathname, at: Date.now() }));
    } catch {}
  });
  window.addEventListener('pageshow', (e) => {
    if (e.persisted) animateFromPrevious();
  });
  reduce.addEventListener('change', () => {
    if (reduce.matches) slide?.cancel();
  });
  // Activating a section link with the keyboard should land on the chapter controls.
  for (const jump of document.querySelectorAll('.workflow-jump')) {
    jump.addEventListener('click', (event) => {
      if (event.detail !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      requestAnimationFrame(() => {
        if (location.hash === jump.hash)
          document.querySelector('#chapters [aria-pressed="true"]')?.focus({ preventScroll: true });
      });
    });
  }
  animateFromPrevious();
})();
