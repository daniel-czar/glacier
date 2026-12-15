/* Illustrated Mail workflow with a fixed timeline and sample text. */
(() => {
  const film = document.getElementById('glacier-film');
  if (!film) return;
  const duration = 30;
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const condition = 'Got a slot this afternoon. Notes by COB.';
  const quote = 'I’m still not sure Sam’s understood what they want on pricing.';
  const guidance = 'Discuss pricing without blaming Sam.';
  const source = [
    'Hi Alex,',
    'Could you <mark>take a quick look</mark> at the proposal before Friday’s pitch? I’ve copied Sam in so you both have the latest version.',
    '<span class="aside">' +
      quote +
      '</span> Could you <mark>rewrite those two pages</mark> while you’re in there?',
    'I’m tied up tomorrow. Once you’re happy with it, would you mind <mark>sending it straight to the client</mark>?',
    'Thanks so much,<br>Mira',
  ];
  const response = [
    'Hi Mira,',
    'I can take a look <em>this afternoon</em> and send you both my notes <em>by close of business</em>. <strong>I’ll flag anything unclear in the pricing.</strong>',
    'Could you take it from there with the edits and the client email?',
    'Alex',
  ];
  const prose = (arr) => arr.map((x) => '<p><span>' + x + '</span></p>').join('');
  const plain = (arr) =>
    arr
      .join(' ')
      .replaceAll('<br>', ' ')
      .replace(/<[^>]+>/g, '');
  const beats = [
    [0, 'It starts with a quick look.', 'Mira writes to Alex, copying Sam. ' + plain(source)],
    [2.4, 'Then a rewrite.', 'The second paragraph asks Alex to rewrite two pages.'],
    [4.1, 'And an email to the client.', 'Mira also asks Alex to send the proposal to the client.'],
    [5.9, 'Sam is copied on this.', 'Sam is the colleague Mira criticises in the email.'],
    [7.6, 'Select the message in Mail.', 'Alex selects the message and opens Glacier.'],
    [9.1, 'What do you want to take on?', 'Alex chooses Decide how to respond in Glacier.'],
    [
      11.4,
      'Just the review.',
      'Stance offers three positions. Alex chooses to review only, leaving edits and delivery to Mira.',
    ],
    [
      13.35,
      'Leave the criticism out.',
      'Alex ticks the optional instruction “' + guidance + '” based on the quote “' + quote + '”',
    ],
    [
      16,
      'When can you get back to them?',
      'With Edit first, Alex adds “' + condition + '” and requests a draft.',
    ],
    [19.9, 'A clear deadline for the review.', 'Glacier suggests this draft. ' + plain(response)],
    [22.65, 'Keep the feedback about the work.', 'The draft addresses pricing without blaming Sam.'],
    [25.05, 'Copy the draft.', 'Alex copies the reviewed draft and closes Glacier.'],
    [26.2, 'Back in Mail, choose Reply All.', 'Alex chooses Reply All in Mail and pastes the wording.'],
    [27.75, 'Yes to the review. Just the review.', 'The reply stays unsent, ready to check in Mail.'],
  ];
  const svg = (paths, fill = 'none') =>
    '<svg aria-hidden="true" width="24" height="24" viewBox="0 0 24 24" fill="' +
    fill +
    '" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">' +
    paths +
    '</svg>';
  const play = svg('<path d="M6 4.5q0-2 2-1l12 7.5q1.5 1 0 2L8 20.5q-2 1-2-1z"/>', 'currentColor');
  const pause = svg(
    '<rect x="5" y="4" width="4" height="16" rx="1"/><rect x="15" y="4" width="4" height="16" rx="1"/>',
    'currentColor',
  );
  const replay = svg('<path d="M4.6 8a8.6 8.6 0 1 1-1 6M4 3v6h6"/>');
  const reply = svg('<path d="M10 4 2 11l8 7v-4c5 0 8 1 12 6-1-8-4-12-12-12z"/>');
  const envelope = svg('<rect x="2" y="4.5" width="20" height="15" rx="3"/><path d="m3 6 9 7 9-7"/>');
  const check = svg('<path d="m5 12 5 5 9-10" stroke-width="3"/>');
  const copy = svg(
    '<rect x="9" y="8" width="12" height="14" rx="3"/><path d="M6 16H5a3 3 0 0 1-3-3V5a3 3 0 0 1 3-3h6a3 3 0 0 1 3 3"/>',
  );
  const clock = (t) => '0:' + String(Math.floor(t)).padStart(2, '0');

  const consideration =
    '<div class="gf-detail"><span class="gf-tick">' +
    check +
    '</span><div><b>' +
    guidance +
    '</b><div class="gf-quote">“' +
    quote +
    '”</div></div></div>';
  const position = 'Review only. Mira edits and sends.';
  film.innerHTML =
    '<div class="gf-player" role="group" aria-label="A quick look, a silent 30-second illustration">' +
    '<div class="gf-scene" aria-hidden="true">' +
    '<div class="gf-mail">' +
    '<div class="gf-toolbar"><span class="gf-dots"><i></i><i></i><i></i></span>' +
    '<span class="gf-app">' +
    envelope +
    ' Mail</span>' +
    '<span class="gf-actions">' +
    reply +
    '<b class="mq-replyall">Reply All</b></span></div>' +
    '<div class="gf-letter">' +
    '<div class="gf-author"><span class="gf-avatar">MK</span><div><strong>Mira Kim</strong><div class="mq-address">To Alex <span>·</span> <b>Cc Sam Lee</b></div></div><span class="gf-date">9:41 AM</span></div>' +
    '<div class="mq-subject">Quick look before Friday?</div>' +
    '<div class="mq-body">' +
    prose(source) +
    '</div>' +
    '<div class="mq-compose"><div>' +
    reply +
    ' <span>To</span> Mira Kim, Sam Lee</div><div class="mq-subject">Re: Quick look before Friday?</div><div class="mq-final">' +
    prose(response) +
    '<i class="gf-caret"></i></div></div>' +
    '</div></div>' +
    '<div class="gf-pad">' +
    '<div class="gf-header"><img src="assets/glacier.webp" alt=""><b>Glacier</b><span class="gf-source">' +
    envelope +
    ' From Mail</span><span class="gf-route"></span></div>' +
    '<div class="gf-step gf-offer"><div>Quick look before Friday? <small>· From Mira Kim</small></div><div class="gf-pick">Decide how to respond <b>/stance</b><span>↩</span></div></div>' +
    '<div class="gf-step gf-choices">' +
    '<div class="gf-label">Positions · Pick one</div>' +
    '<div class="gf-option"><span>1</span>Review, rewrite and send the proposal</div>' +
    '<div class="gf-option"><span>2</span>' +
    position +
    '</div>' +
    '<div class="gf-option"><span>3</span>Decline the request</div>' +
    '<div class="gf-label mq-optional">Also handle · Optional</div>' +
    consideration +
    '<div class="gf-footer"><span><kbd>↩</kbd> Draft</span><span><kbd>a</kbd> <span class="gf-ticklabel">Tick</span></span><span class="gf-editkey"><kbd>⌥↩</kbd> Edit first</span></div>' +
    '</div>' +
    '<div class="gf-step gf-edit"><div class="gf-label">Your position</div><div class="mq-position">' +
    position +
    '</div>' +
    consideration +
    '<div class="gf-label">Your note</div><div class="gf-note"><span></span><i class="gf-caret"></i></div>' +
    '<div class="gf-footer"><span>Your model</span><span><kbd>↩</kbd> Draft email</span></div>' +
    '</div>' +
    '<div class="gf-step gf-result"><div class="gf-label">Draft reply</div><div class="gf-answer">' +
    prose(response) +
    '</div>' +
    '<div class="gf-footer"><span>Your model</span><span><kbd>↩</kbd> Copy and close <span class="gf-copy">' +
    copy +
    '</span></span></div>' +
    '</div>' +
    '</div>' +
    '<div class="gf-captions"><span class="gf-key"></span><span class="gf-caption"></span></div>' +
    '</div>' +
    `<div class="gf-controls">
        <button type="button" class="gf-toggle"></button>
        <span class="gf-now" aria-hidden="true"></span>
        <input type="range" min="0" max="30" step="0.05" value="0" aria-label="Film position">
        <span aria-hidden="true">0:30</span>
      </div>
    </div>
    <div class="gf-meta">
      <div>Illustrated example with shortened waits. You choose the position. The model drafts and checks the wording. Nothing is sent.</div>
      <details>
        <summary>Transcript ${svg('<path d="m5 9 7 7 7-7"/>')}</summary>
        <ol>${beats.map(([seconds, , text]) => '<li><time>' + clock(seconds) + '</time><span>' + text + '</span></li>').join('')}</ol>
      </details>
      <a class="workflow-jump" href="#spotlights">More workflows <svg class="jump-arrow" width="16" height="16" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.9" aria-hidden="true"><path d="M10 3v14m-6-6 6 6 6-6"/></svg></a>
    </div>`;

  const el = (sel) => film.querySelector(sel);
  const scene = el('.gf-scene'),
    pad = el('.gf-pad'),
    toggle = el('.gf-toggle');
  const range = el('input'),
    note = el('.gf-note span'),
    caption = el('.gf-caption'),
    key = el('.gf-key'),
    route = el('.gf-route');
  const now = el('.gf-now'),
    tickLabel = el('.gf-ticklabel');
  const steps = [...film.querySelectorAll('.gf-step')];
  let positionTime = 0,
    poster = true,
    playing = false,
    frame,
    start;
  const setText = (node, value) => {
    if (node.textContent !== value) node.textContent = value;
  };
  const ease = (t, a, b) => {
    const u = Math.min(1, Math.max(0, (t - a) / (b - a)));
    return motion.matches ? Number(u > 0) : u * u * (3 - 2 * u);
  };
  function render() {
    const t = poster ? 15.15 : positionTime;
    const rise = ease(t, 8.5, 8.94) - ease(t, 25.55, 26.06);
    const step = t < 10.5 ? 0 : t < 16.2 ? 1 : t < 19.9 ? 2 : 3;
    const ticked = t >= 14.04;
    const active = t >= 11.5;
    const cue = [
      [10, 10.48, '↩'],
      [11.46, 12.12, '↓'],
      [14, 14.67, 'A'],
      [15.75, 16.18, '⌥ ↩'],
      [19.08, 19.82, '↩'],
      [25.08, 25.7, '↩'],
      [27.24, 27.85, '⌘ V'],
    ].find(([a, b]) => t >= a && t < b);
    scene.style.setProperty('--blink', !playing || motion.matches || t % 1 < 0.57 ? 1 : 0);
    scene.style.setProperty('--tint', ease(t, 8.38, 8.94) - ease(t, 25.6, 26));
    scene.style.setProperty('--nudge', (ease(t, 8.32, 8.87) - ease(t, 25.55, 26)) * -4 + '%');
    scene.classList.toggle('mq-cc', t >= 5.87 && t < 25.86);
    scene.classList.toggle('mq-show-source', t >= 7.6 && t < 10.6);
    scene.classList.toggle('mq-chooser', step === 1);
    scene.classList.toggle('mq-marked', active);
    scene.classList.toggle('gf-ticked', ticked);
    scene.classList.toggle('gf-choosing', t >= 15.72);
    scene.classList.toggle('mq-check-time', t >= 20.25 && t < 22.65);
    scene.classList.toggle('mq-check-price', t >= 22.65 && t < 25.08);
    scene.classList.toggle('gf-copied', t >= 25.08);
    scene.classList.toggle('mq-click-reply', t >= 26.25 && t < 26.9);
    scene.classList.toggle('gf-return', t >= 26.9);
    scene.classList.toggle('mq-paste', t >= 27.43);
    for (const [i, t0] of [0.8, 2.38, 4.05].entries())
      scene.style.setProperty('--ask' + i, 100 * ease(t, t0, t0 + 0.38) + '%');
    scene.style.setProperty('--selection', 100 * ease(t, 7.63, 8.43) + '%');
    pad.style.opacity = rise;
    pad.style.transform = 'translateY(' + (1 - rise) * 6 + '%) scale(' + (0.962 + rise * 0.038) + ')';
    steps.forEach((s, i) => (s.hidden = step !== i));
    setText(route, ['', '/stance', '/email', '/email'][step]);
    setText(tickLabel, ticked ? '1 ticked' : 'Tick');
    const split = condition.indexOf(' Notes');
    const typed = (a, b) => Math.max(0, Math.min(1, (t - a) / (b - a)));
    const written = Math.floor(split * typed(16.42, 17.82) + (condition.length - split) * typed(18, 18.79));
    setText(note, condition.slice(0, written));
    setText(caption, poster ? 'You decide where the favour ends.' : beats.filter(([s]) => s <= t).at(-1)[1]);
    key.hidden = !cue;
    if (cue) setText(key, cue[2]);
    setText(now, clock(positionTime));
    range.value = positionTime;
    range.style.setProperty('--done', (positionTime / duration) * 100 + '%');
    range.setAttribute('aria-valuetext', Math.floor(positionTime) + ' of 30 seconds');
  }
  function controls() {
    const ended = positionTime >= duration;
    const label = playing ? 'Pause' : ended ? 'Replay' : 'Play';
    toggle.innerHTML = (playing ? pause : ended ? replay : play) + '<span>' + label + '</span>';
    toggle.setAttribute('aria-label', label + ' the Mail film');
  }
  function stop() {
    cancelAnimationFrame(frame);
    playing = false;
    render();
    controls();
  }
  function animate() {
    positionTime = Math.min(duration, (performance.now() - start) / 1000);
    if (positionTime === duration) return stop();
    render();
    frame = requestAnimationFrame(animate);
  }
  function playFilm(restart = false) {
    cancelAnimationFrame(frame);
    poster = false;
    if (restart || positionTime >= duration) positionTime = 0;
    start = performance.now() - positionTime * 1000;
    playing = true;
    controls();
    animate();
  }
  function togglePlay() {
    if (playing) stop();
    else playFilm();
  }
  function seek(t) {
    poster = false;
    positionTime = Math.max(0, Math.min(duration, t));
    if (positionTime === duration) return stop();
    start = performance.now() - positionTime * 1000;
    render();
    controls();
  }
  el('.workflow-jump').addEventListener('click', () => {
    if (playing) stop();
  });
  toggle.addEventListener('click', togglePlay);
  scene.addEventListener('click', togglePlay);
  range.addEventListener('input', () => seek(Number(range.value)));
  range.addEventListener('keydown', (event) => {
    if (event.key === ' ') {
      event.preventDefault();
      togglePlay();
    }
    const offset = { ArrowLeft: -1, ArrowRight: 1, ArrowDown: -1, ArrowUp: 1 }[event.key];
    if (offset) {
      event.preventDefault();
      seek(positionTime + offset);
    }
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden && playing) stop();
  });
  film.addEventListener('glacier:play', () => {
    playFilm(true);
    toggle.focus({ preventScroll: true });
  });
  render();
  controls();
  if (new URLSearchParams(location.search).get('play') === '1' && !motion.matches) {
    window.addEventListener(
      'load',
      () => {
        requestAnimationFrame(() => {
          el('.gf-player').scrollIntoView({ block: 'center', behavior: 'instant' });
          playFilm(true);
        });
      },
      { once: true },
    );
  }
})();
