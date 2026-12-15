// Independent, scrubbable examples below the short hero scenes.
(() => {
  const panel = $id('spotPlayer'),
    stage = $id('spotScene'),
    cue = $id('spotCue');
  const buttons = [...document.querySelectorAll('#chapters button')];
  let controller;
  function guitar(host) {
    host.innerHTML =
      '<div class="reel-act thought"></div><div class="reel-act model"></div><div id="carry">virtuous cycle</div>';
    const [words, map, carry] = host.children;
    const pair = createGlacierScenes({ words, map, carry, carousel: false });
    return (t) => {
      const second = t >= 5.16;
      words.style.opacity = 1 - Math.max(0, Math.min(1, (t - 5.15) / 0.09));
      map.style.opacity = second ? 1 : 0;
      if (t < 5.25) pair.paintTip(t);
      if (second) pair.paintMap(t - 5.24);
      pair.bridge(t);
    };
  }
  const stories = {
    paper: {
      title: 'A reading list you can scan.',
      text: 'Find the paper by author and year. Turn its DOI link into a QR code for your reading group’s handout.',
      route: 'Registry lookup · QR on this Mac',
      duration: 14.8,
      poster: 10.6,
      init: createPaperQRAct,
      beats: [
        [0, 'pa  ⇥', 'Find the paper by author and year.'],
        [1.5, '', 'Check the title.'],
        [3.1, 'Tab × 2', 'Choose the DOI link.'],
        [5.1, '↩', 'Copy the link.'],
        [6.3, 'qr  ⇥', 'Open QR.'],
        [7.65, '⌘ V', 'Paste the link.'],
        [9.25, '', 'Glacier makes the code on your Mac.'],
        [11.55, '↩', 'Copy the QR image.'],
        [12.8, '⌘ V', 'Add it to the handout.'],
      ],
    },
    idea: {
      title: 'Why do I keep playing?',
      text: 'You know that one small win leads to another. Find the phrase for it, then sketch the pattern in your guitar journal.',
      route: 'Tip & Map · Uses your model',
      duration: 14.8,
      poster: 3.88,
      init: guitar,
      beats: [
        [0, 'tt  ⇥', 'Start with Tip.'],
        [1.52, '↩', 'A few clues are enough.'],
        [2.86, '→', '“Virtuous cycle.” That’s it.'],
        [4.23, '↩', 'Copy the phrase.'],
        [5.18, 'mp  ⇥', 'Open Map.'],
        [6.22, '⌘ V', 'Paste it into a new question.'],
        [7.25, '', 'Add “of guitar practice”.'],
        [8.15, '↩', 'Draw it as a loop.'],
        [9.95, '', 'More practice can make playing more fun.'],
        [11.63, '↩', 'Copy the diagram.'],
        [12.61, '⌘ V', 'Keep it with your practice notes.'],
      ],
    },
    find: {
      title: 'Right file. Which folder?',
      text: 'Find the PDFs in your search folders. Reveal one in Finder to see the slides and notes beside it.',
      route: 'Local filters · On this Mac',
      duration: 9.5,
      poster: 5.74,
      init: createFileAct,
      beats: [
        [0, '', 'Filter by file type.'],
        [2.3, '↓ × 2', 'Choose Polar systems.pdf.'],
        [4.65, '⌘ ↩', 'Reveal it in Finder.'],
        [7.1, '', 'There it is, next to your notes.'],
      ],
    },
  };
  function open(button, user) {
    controller?.dispose();
    const id = button.dataset.story,
      story = stories[id];
    buttons.forEach((el) => el.setAttribute('aria-pressed', el === button));
    $id('spot-title').textContent = story.title;
    $id('spot-blurb').textContent = story.text;
    $id('spot-label').textContent = story.route + ' · Illustration';
    $id('spot-label').parentElement.dataset.title = button.querySelector('b').firstChild.textContent;
    stage.setAttribute('aria-label', story.text);
    stage.innerHTML = '<div class="reel-art" aria-hidden="true"><div class="workflow-host"></div></div>';
    stage.firstChild.style.transform = 'scale(' + stage.clientWidth / 760 + ')';
    const paint = story.init(stage.querySelector('.workflow-host'));
    const draw = (t) => {
      paint(t);
      const [start, key, message] = story.beats.findLast(([at]) => at <= t);
      if (cue.lastElementChild.textContent !== message) {
        cue.lastElementChild.textContent = message;
        cue.firstElementChild.textContent = key;
        cue.firstElementChild.hidden = !key;
      }
      cue.firstElementChild.classList.toggle('tap', start > 0 && t < start + 0.24);
    };
    controller = makePlayer(panel, story.duration, draw, {
      poster: story.poster,
      auto: true,
      hold: user ? 160 : 450,
      threshold: 0.55,
    });
    if (user && !reduceMotion.matches)
      stage.animate(
        [
          { opacity: 0.2, transform: 'translateY(8px)' },
          { opacity: 1, transform: 'none' },
        ],
        { duration: 280, easing: 'ease-out' },
      );
  }
  buttons.forEach((b, i) => {
    b.onclick = () => open(b, true);
    b.onkeydown = (e) => {
      if (!['ArrowUp', 'ArrowDown', 'ArrowRight', 'ArrowLeft', 'Home', 'End'].includes(e.key)) return;
      e.preventDefault();
      const direction = ['ArrowRight', 'ArrowDown'].includes(e.key) ? 1 : -1;
      const next =
        e.key === 'Home'
          ? 0
          : e.key === 'End'
            ? buttons.length - 1
            : (i + direction + buttons.length) % buttons.length;
      buttons[next].focus({ preventScroll: true });
      buttons[next].click();
    };
  });
  const hashes = { '#tip-map': 'idea', '#paper-qr': 'paper', '#find-file': 'find' };
  const fromLink = () => buttons.find((b) => b.dataset.story === hashes[location.hash]);
  open(fromLink() || buttons[0], false);
  window.addEventListener('hashchange', () => {
    const target = fromLink();
    if (target) open(target, true);
  });
  fitScene(stage, 760, 490);
})();
