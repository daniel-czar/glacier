// Autoplay runs only while the demonstration is visible. The current task owns its clock.
(() => {
  const player = $id('reel'),
    caption = player.querySelector('.reel-caption'),
    toggle = $id('reel-toggle');
  const prev = player.querySelector('.scene-skip.back'),
    next = player.querySelector('.scene-skip.forward');
  const words = $id('words'),
    map = $id('drawing'),
    clips = $id('clippings');
  const { paintTip, paintMap } = window.createGlacierScenes({ words, map, carousel: true });
  const paintCollect = window.createCollectAct(clips);
  const smooth = (t, a, b) => {
    const u = Math.max(0, Math.min(1, (t - a) / (b - a)));
    return u * u * (3 - 2 * u);
  };
  const scenes = [
    {
      el: words,
      duration: 9.55,
      poster: 8.31,
      ink: 4.48,
      route: 'Tip · Uses your model',
      paint: (t) => paintTip(t - 2.2),
      beats: [
        [0, '', 'Mid-reply. What’s the word?'],
        [1.82, 'tt  ⇥', 'Open Tip over Messages.'],
        [3.58, '↩', 'Ask with the clues you remember.'],
        [4.67, '', '“Mandela effect.” That’s it.'],
        [6.33, '↩', 'Copy the phrase.'],
        [7.28, '⌘ V', 'Back to your reply. No browser needed.'],
      ],
    },
    {
      el: map,
      duration: 10.45,
      poster: 6.72,
      ink: 4.5,
      route: 'Map · Uses your model',
      paint: (t) => paintMap((t - 1.6) * 1.17),
      beats: [
        [0, '', 'Wait, how does that work?'],
        [1.51, 'mp  ⇥', 'Open Map over the article.'],
        [2.67, '', 'Ask for a feedback loop.'],
        [3.94, '↩', 'Trace what leads to what.'],
        [5.82, '', 'Less ice means more heat absorbed.'],
        [6.78, 'Space', 'Take a closer look.'],
        [8.62, 'Esc × 2', 'Back to the same paragraph.'],
      ],
    },
    {
      el: clips,
      duration: 7.65,
      poster: 4.71,
      ink: 5.74,
      route: 'Collect · On this Mac',
      paint: paintCollect,
      beats: [
        [0, 'Collect', 'Save the event from Safari.'],
        [1.5, 'Collect', 'Add the time from Calendar.'],
        [3, 'Collect', 'And the meeting spot from Messages.'],
        [4.4, '', 'Three selections, in order.'],
        [5.33, 'Paste All', 'Drop them into Notes.'],
        [6.4, '', 'Weekend planned.'],
      ],
    },
  ];
  const tabs = [...player.querySelectorAll('.reel-choices button')];
  const titles = [...document.querySelectorAll('.reel-title')];
  const label = (i) => tabs[(i + tabs.length) % tabs.length].textContent.trim();
  let active = 0,
    elapsed = 0,
    playing = false,
    manualPause = false,
    visible = false,
    raf = 0,
    start = 0,
    last = -Infinity;
  let cue = '',
    transition = null;
  function select(index) {
    active = (index + scenes.length) % scenes.length;
    scenes.forEach((s, i) => {
      const selected = i === active;
      s.el.hidden = !selected;
      tabs[i].setAttribute('aria-pressed', String(selected));
      tabs[i].style.setProperty('--played', '0');
      titles[i].setAttribute('aria-hidden', String(!selected));
      titles[i].style.opacity = selected ? '1' : '0';
    });
    prev.title = 'Previous · ' + label(active - 1);
    next.title = 'Next · ' + label(active + 1);
    $id('act-route').textContent = scenes[active].route;
    cue = '';
  }
  function show(t) {
    const scene = scenes[active];
    elapsed = t;
    scene.paint(t);
    const [at, key, text] = scene.beats.findLast(([at]) => at <= t);
    if (cue !== text) {
      cue = text;
      const keycap = caption.querySelector('kbd');
      keycap.textContent = key;
      keycap.hidden = !key;
      caption.lastElementChild.textContent = text;
    }
    caption.querySelector('kbd').classList.toggle('tap', at > 0 && t < at + 0.23);
    tabs[active].style.setProperty('--played', String(Math.min(t / scene.duration, 1)));
    titles[active].querySelector('path').style.strokeDashoffset = 1 - smooth(t, scene.ink, scene.ink + 0.57);
  }
  function change(index, dir = 1, forcePlay = false) {
    transition?.forEach((animation) => animation.cancel());
    const animate = !reduceMotion.matches;
    select(index);
    if (forcePlay) manualPause = false;
    const run = forcePlay || (!manualPause && animate);
    show(run ? 0 : scenes[active].poster);
    if (animate) {
      const opts = { duration: 330, easing: 'cubic-bezier(.15,.7,.25,1)' };
      transition = [
        scenes[active].el.animate(
          [
            { opacity: 0.12, transform: 'translateX(' + dir * 42 + 'px) scale(.978)' },
            { opacity: 1, transform: 'none' },
          ],
          opts,
        ),
        titles[active].animate(
          [
            { opacity: 0, transform: 'translateY(' + dir * 12 + 'px)' },
            { opacity: 1, transform: 'none' },
          ],
          opts,
        ),
      ];
    }
    start = performance.now() - elapsed * 1000;
    last = -Infinity;
    if (forcePlay) sync();
  }
  function controls() {
    const mode = playing ? 'pause' : 'play';
    toggle.innerHTML = glyph(mode);
    toggle.setAttribute('aria-label', (playing ? 'Pause' : 'Play') + ' feature carousel');
    toggle.title = playing ? 'Pause' : 'Play';
  }
  function tick(now) {
    if (!playing) return;
    const t = Math.max(0, (now - start) / 1000);
    if (t >= scenes[active].duration) change(active + 1);
    else if (now - last > 22) {
      show(t);
      last = now;
    }
    raf = requestAnimationFrame(tick);
  }
  function sync() {
    const run = visible && !document.hidden && !manualPause;
    if (run === playing) return;
    playing = run;
    cancelAnimationFrame(raf);
    controls();
    if (run) {
      start = performance.now() - elapsed * 1000;
      last = -Infinity;
      raf = requestAnimationFrame(tick);
    }
  }
  function pause() {
    manualPause = true;
    sync();
  }
  function step(dir) {
    change(active + dir, dir);
  }
  prev.onclick = () => step(-1);
  next.onclick = () => step(1);
  tabs.forEach((tab, i) => (tab.onclick = () => change(i, i < active ? -1 : 1)));
  player.addEventListener('keydown', (e) => {
    if (!['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) return;
    e.preventDefault();
    if (e.key === 'Home' || e.key === 'End') change(e.key === 'Home' ? 0 : 2);
    else step(e.key === 'ArrowRight' ? 1 : -1);
    if (tabs.includes(e.target)) tabs[active].focus({ preventScroll: true });
  });
  toggle.onclick = () => {
    if (playing) pause();
    else {
      if (reduceMotion.matches && elapsed === scenes[active].poster) show(0);
      manualPause = false;
      sync();
    }
  };
  // The tool library routes back to the exact example, even while the user is scrolled away.
  window.tipPlayer = { replay: () => change(0, 1, true) };
  window.mapPlayer = { start: () => change(1, 1, true), stop: pause };
  window.collectPlayer = { start: () => change(2, 1, true) };
  document.addEventListener('visibilitychange', sync);
  reduceMotion.addEventListener('change', () => {
    if (reduceMotion.matches) {
      pause();
      show(scenes[active].poster);
    }
  });
  const observer = new IntersectionObserver(
    ([entry]) => {
      visible = entry.isIntersecting && entry.intersectionRatio >= 0.38;
      sync();
    },
    { threshold: [0, 0.38] },
  );
  fitScene($id('reel-scene'), 760, 490);
  manualPause = reduceMotion.matches;
  select(0);
  show(manualPause ? scenes[0].poster : 0);
  controls();
  observer.observe(player);
})();
