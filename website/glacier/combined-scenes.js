// Self-contained illustrations. One drawing vocabulary for the carousel and the connected workflow.
window.createGlacierScenes = function ({ words, map, carry, carousel }) {
  const clip = (x) => Math.max(0, Math.min(x, 1));
  const unit = (t, a, b) => clip((t - a) / (b - a));
  const smooth = (t, a, b) => {
    const u = unit(t, a, b);
    return u * u * (3 - 2 * u);
  };
  const glide = (t, a, b) => 1 - Math.pow(1 - unit(t, a, b), 3);
  const lift = (t, a, b) => Math.sin(Math.PI * unit(t, a, b));
  const renderText = (el, str) => {
    if (el.textContent !== str) el.textContent = str;
  };
  const markup = (el, str) => {
    if (el._curr !== str) {
      el.innerHTML = str;
      el._curr = str;
    }
  };
  const command = (key, label, press) =>
    '<span class="r-shortcut' + (press ? ' active' : '') + '"><kbd>' + key + '</kbd>' + label + '</span>';
  const badge = (label) => '<span class="r-badge">' + label + '</span>';
  const doc = (name, body) =>
    '<div class="r-sheet"><div class="r-bar"><i></i>' + name + '</div>' + body + '</div>';
  const panel = (name, inner) =>
    '<div class="r-pad"><div class="r-input"><span class="r-type"></span>' +
    badge(name) +
    '</div><div class="r-display">' +
    inner +
    '</div><div class="r-bottom"><span></span><div class="r-keyset"></div></div></div>';
  function bind(host) {
    const q = (s) => host.querySelector(s);
    return {
      sheet: q('.r-sheet'),
      pad: q('.r-pad'),
      field: q('.r-type'),
      badge: q('.r-badge'),
      body: q('.r-display'),
      status: q('.r-bottom span'),
      keys: q('.r-keyset'),
    };
  }
  function focus(ui, amount, expand, height, zoom = 0) {
    ui.sheet.style.opacity = 1 - 0.96 * expand * amount;
    ui.sheet.style.transform = 'translate(-50%,-50%) scale(' + (1 - 0.045 * amount) + ')';
    ui.sheet.style.filter = 'blur(' + amount * 2.35 + 'px)';
    ui.pad.style.opacity = amount;
    ui.pad.style.transform =
      'translate(-50%,-50%) translateY(' +
      (1 - amount) * 10 +
      'px) scale(' +
      (0.962 + 0.038 * amount + zoom) +
      ')';
    ui.body.style.height = height * expand + 'px';
  }
  function messagesWindow() {
    return (
      '<div class="r-sheet chat-window">' +
      '<div class="r-bar"><i></i><div class="chat-brand"><svg width="26" height="26" viewBox="0 0 32 32"><rect x="1" y="1" width="30" height="30" rx="8" fill="#24bf61"/><path d="M16 6Q5 6 5 15Q5 20 11 23L9 27L16 24Q27 24 27 15Q27 6 16 6" fill="white"/></svg>Messages</div></div>' +
      '<div class="chat-contact"><span>M</span>Mia<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><rect x="2" y="5" width="14" height="14" rx="4"/><path d="M16 10l6-4v12l-6-4Z"/></svg></div>' +
      '<div class="chat-log"><div class="chat-out">I swear he said that line in the film.</div><div class="chat-in">Same! I just rewatched it. He never does.</div></div>' +
      '<div class="chat-row"><span class="chat-plus">+</span><div class="chat-draft"><span class="start"></span><strong>Mandela effect</strong><span class="chat-end">!</span><i class="chat-caret"></i><div class="chat-send"><svg viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20V4m-7 7 7-7 7 7"/></svg></div></div></div></div>'
    );
  }
  function readerWindow() {
    return (
      '<div class="r-sheet reader-window">' +
      '<div class="r-bar"><i></i><span class="reader-nav">‹　›</span><span class="reader-location">Field Notes　·　Reader</span></div>' +
      '<div class="article-banner"></div><article class="article-text"><small>THE ARCTIC OCEAN</small>' +
      '<h3>Why does melting speed up?</h3>' +
      '<p>As sea ice melts, the ocean absorbs more sunlight. This is called the <mark>ice–albedo feedback</mark>.</p></article></div>'
    );
  }
  // Both panels in the connected example sit over the same journal entry.
  const lesson = doc(
    'Practice journal · Notes',
    '<div class="r-page guitar-page"><h3>What keeps me playing?</h3><span class="r-insert"></span><div class="r-paste"></div></div>',
  );
  const guesses = carousel
    ? [
        ['Names', 'Mandela effect', 'shared false memory', 'déjà vu', 'feels familiar'],
        ['Words', 'misquote', 'a line recalled wrongly', 'false memory', 'a mistaken recall'],
        ['Umbrellas', 'social memory', 'group recollection', 'memory bias', 'a distorted recall'],
        ['Nearby', 'movie quotes', 'famous lines', 'urban legends', 'circulating stories'],
      ]
    : [
        ['Names', 'snowball effect', 'momentum builds', 'virtuous cycle', 'progress feeds progress'],
        ['Words', 'momentum', 'keeps you going', 'breakthrough', 'a big step forward'],
        ['Umbrellas', 'feedback loop', 'output affects input', 'reinforcement', 'a habit grows stronger'],
        ['Nearby', 'small victory', 'a little success', 'winning streak', 'success in a row'],
      ];
  const rows = guesses
    .map(
      ([group, a, aa, b, bb]) =>
        '<div class="r-row"><span>' +
        group +
        '</span><div class="r-guess"><b>' +
        a +
        '</b><small>' +
        aa +
        '</small></div><div class="r-guess"><b>' +
        b +
        '</b><small>' +
        bb +
        '</small></div></div>',
    )
    .join('');
  words.innerHTML =
    (carousel ? messagesWindow() : lesson) + panel('Tip', '<div class="r-rows">' + rows + '</div>');
  const tip = bind(words),
    lines = [...words.querySelectorAll('.r-row')];
  const cue = carousel ? 'everyone remembers it wrong' : 'one small win leads to another';
  const [left, right] = lines[0].querySelectorAll('div');
  const win = carousel ? left : right;
  const inserted = words.querySelector('.chat-draft strong');
  function paintTip(t) {
    const show = glide(t, 1.94, 2.44),
      leave = smooth(t, 4.7, 5.09);
    focus(tip, (1 - leave) * glide(t, -0.28, 0.05), show, 299, 0.02 * lift(t, 3.32, 4.64));
    tip.badge.style.opacity = smooth(t, 0.23, 0.5);
    const length = Math.floor(
      cue.length * (0.32 * unit(t, 0.38, 0.76) + 0.37 * unit(t, 0.76, 1.21) + 0.31 * unit(t, 1.22, 1.62)),
    );
    renderText(tip.field, t < 0.32 ? 'tt' : cue.slice(0, length));
    tip.field.style.setProperty('--caret', 1 - smooth(t, 1.53, 1.85));
    lines.forEach((row, i) => {
      const s = glide(t, 2.02 + 0.085 * i, 2.33 + 0.085 * i);
      row.style.opacity = s * (i ? 1 - 0.21 * smooth(t, 3.08, 3.42) : 1);
      row.style.transform = 'translateY(' + (1 - s) * 14 + 'px)';
    });
    const toRight = carousel ? 0 : smooth(t, 2.94, 3.2);
    left.style.background = 'rgba(182,217,255,' + 0.71 * (1 - toRight) + ')';
    right.style.background = 'rgba(182,217,255,' + 0.77 * toRight + ')';
    const found = carousel ? 2.45 : 3.18;
    win.classList.toggle('win', t > found);
    win.style.transform = 'scale(' + (1 + 0.05 * lift(t, found, found + 0.5)) + ')';
    win.style.boxShadow = 'inset 0 0 0 2px rgba(49,134,221,' + 0.47 * smooth(t, found, found + 0.34) + ')';
    renderText(
      tip.status,
      t < 0.32
        ? '⇥  Tip'
        : t < 1.78
          ? ''
          : t < 2.22
            ? 'Guessing…'
            : t < found
              ? '8 shown'
              : carousel
                ? 'Mandela effect'
                : 'virtuous cycle',
    );
    markup(
      tip.keys,
      t < 0.32
        ? ''
        : t < 2.21
          ? command('↩', 'Guess', t > 1.6 && t < 1.95)
          : command('⇧↩', 'Nearer') + command('⇥', 'Lens') + command('↩', 'Copy and close', t > 4.38),
    );
    if (inserted) {
      const insertAt = 5.28;
      const lead = words.querySelector('.chat-draft .start');
      renderText(lead, 'That’s the '.slice(0, Math.floor(unit(t, -1.23, -0.52) * 11)));
      inserted.style.display = t >= insertAt ? 'inline' : 'none';
      inserted.style.setProperty(
        '--marker',
        100 * smooth(t, insertAt, 5.63) * (1 - smooth(t, 6.12, 6.73)) + '%',
      );
      words.querySelector('.chat-end').style.display = t >= 5.87 ? 'inline' : 'none';
      words.querySelector('.chat-caret').style.opacity =
        t >= -0.32 && t < 5.12 ? 0 : 0.65 + 0.35 * Math.cos(8 * t);
      words.querySelector('.chat-send').classList.toggle('filled', t >= -1.12);
    }
  }

  // Compact illustrations of the seven real Map forms.
  const minis = window.reelMapIcons;
  const palette = Object.entries(minis)
    .map(
      ([name, paths]) =>
        '<div class="r-mini" data-kind="' +
        name +
        '"><svg viewBox="0 0 120 70">' +
        paths +
        '</svg>' +
        name +
        '</div>',
    )
    .join('');
  const labels = carousel
    ? ['Sea ice loss', 'Open water', 'Heat absorbed', 'Water temperature']
    : ['Practice', 'Skill', 'Enjoyment', 'Motivation'];
  const coords = [
    [341, 31],
    [566, 127],
    [341, 223],
    [116, 127],
  ];
  const edges = [
    [396, 53, 510, 105],
    [510, 149, 396, 201],
    [286, 201, 172, 149],
    [172, 105, 286, 53],
  ];
  const honesty = carousel
    ? 'Seasonal changes in sunlight and currents.'
    : 'Plateaus, fatigue and days away from the guitar.';
  const graph =
    '<svg class="r-loop" viewBox="0 0 682 255" fill="none" text-anchor="middle">' +
    edges
      .map(
        ([x, y, u, v]) =>
          '<g class="r-edge"><path d="M' +
          x +
          ' ' +
          y +
          ' L' +
          u +
          ' ' +
          v +
          '" stroke="#2c5e85" stroke-width="2.4" pathLength="1" stroke-dasharray="1"/><path d="M-11 -5 0 0 -11 5" transform="translate(' +
          u +
          ' ' +
          v +
          ') rotate(' +
          (Math.atan2(v - y, u - x) * 180) / Math.PI +
          ')" stroke="#2c5e85" stroke-width="2.4"/><text x="' +
          (x + u) / 2 +
          '" y="' +
          ((y + v) / 2 - 12) +
          '" fill="#26668f" font-size="24">+</text></g>',
      )
      .join('') +
    coords
      .map(
        ([x, y], i) =>
          '<g transform="translate(' +
          x +
          ' ' +
          y +
          ')"><g class="r-node"><rect x="-100" y="-22" width="200" height="44" rx="11" stroke="#527c9c" stroke-width="1.7" fill="#f3faff"/><text font-weight="570" font-size="22" y="7" fill="#143a57">' +
          labels[i] +
          '</text></g></g>',
      )
      .join('') +
    '<g class="r-core"><circle cx="341" cy="114" r="26" fill="#0c395d"/><text x="341" y="122" font-size="23" font-weight="650" fill="white">R</text><text x="341" y="171" font-size="19" fill="#335b7c">reinforcing</text></g></svg><div class="r-limit"><b>Leaves out</b>' +
    honesty +
    '</div>';
  const deck = carousel ? readerWindow() : lesson;
  map.innerHTML =
    deck +
    panel('Map', '<div class="r-palette">' + palette + '</div><div class="r-result">' + graph + '</div>');
  const mp = bind(map);
  const pasted = map.querySelector('.r-paste'),
    insert = map.querySelector('.r-insert');
  if (pasted) pasted.innerHTML = graph;
  const quick = carousel ? document.createElement('div') : null;
  if (quick) {
    quick.className = 'quick-sheet';
    quick.innerHTML =
      '<div class="quick-header"><span>×</span>Quick Look</div><div class="quick-body">' + graph + '</div>';
    map.append(quick);
  }
  const result = map.querySelector('.r-result'),
    chooser = map.querySelector('.r-palette');
  const loop = chooser.querySelector('[data-kind="Loop"]'),
    limit = result.querySelector('.r-limit'),
    core = result.querySelector('.r-core');
  const nodes = [...result.querySelectorAll('.r-node')],
    arrows = [...result.querySelectorAll('.r-edge')];
  const query = carousel ? 'Ice–albedo feedback as loop' : ' of guitar practice as loop';
  function paintMap(t) {
    const open = glide(t, 0, 0.32),
      expand = glide(t, 0.58, 1.03),
      draw = smooth(t, 3.17, 3.52),
      close = carousel ? smooth(t, 8.68, 9.04) : smooth(t, 6.9, 7.23);
    const place = glide(t, 7.49, 7.81);
    focus(mp, open * (1 - close), expand, 305, 0.02 * lift(t, 5.15, 6.8));
    mp.badge.style.opacity = expand;
    const tail = query.slice(0, Math.floor(query.length * unit(t, carousel ? 1.02 : 1.55, 2.89)));
    const fromTip = !carousel && t >= 1.14 ? '<strong>virtuous cycle</strong>' : '';
    markup(
      mp.field,
      t < 0.56 ? (t < 0.22 ? 'm' : 'mp') : fromTip + tail.replace('as loop', '<em>as loop</em>'),
    );
    mp.field.style.setProperty('--term', 100 * (1 - smooth(t, 1.6, 2.2)) + '%');
    mp.field.style.setProperty('--caret', 1 - smooth(t, 2.97, 3.19));
    chooser.style.opacity = expand * (1 - draw);
    loop.style.background = 'rgba(25,118,207,' + 0.13 * smooth(t, 2.64, 2.92) + ')';
    result.style.opacity = draw;
    nodes.forEach((node, i) => {
      const at = 3.33 + i * 0.36,
        v = glide(t, at, at + 0.28);
      node.style.opacity = v;
      node.setAttribute('transform', 'scale(' + (0.84 + 0.16 * v) + ')');
      const line = arrows[i];
      line.children[0].style.strokeDashoffset = 1 - smooth(t, at + 0.1, at + 0.42);
      line.children[1].style.opacity = smooth(t, at + 0.32, at + 0.44);
      line.children[2].style.opacity = smooth(t, at + 0.23, at + 0.38);
    });
    core.style.opacity = smooth(t, 4.81, 5.12);
    limit.style.opacity = smooth(t, 5.01, 5.33);
    limit.style.setProperty('--marker', smooth(t, 5.38, 6.08) * 100 + '%');
    const active = t > 3.32;
    renderText(
      mp.status,
      t < 0.56
        ? '⇥  Map'
        : active
          ? 'Loop · Arrows show increases'
          : t >= 2.95
            ? 'Working…'
            : 'Choose a form or type a question',
    );
    markup(
      mp.keys,
      active
        ? command('↩', 'Copy and close', !carousel && t >= 6.64) +
            command('␣', 'Larger', carousel && t > 5.95 && t < 6.45)
        : '<span>' + (t > 1.1 && t < 3.12 ? command('↩', 'Generate', t > 2.88) : '') + '</span>',
    );
    if (carousel) {
      const large = smooth(t, 6.13, 6.51) * (1 - smooth(t, 8.25, 8.61));
      quick.style.opacity = large;
      quick.style.transform = 'translate(-50%,-50%) scale(' + (0.925 + 0.075 * large) + ')';
      quick.querySelector('.r-limit').style.setProperty('--marker', '0%');
      mp.pad.style.opacity = open * (1 - large) * (1 - close);
      mp.sheet.querySelector('.article-text mark').style.backgroundSize =
        100 * (1 - smooth(t, 0, 0.4) + smooth(t, 8.94, 9.6)) + '% 100%';
      return;
    }
    insert.style.opacity = 1 - place;
    pasted.style.opacity = place;
    pasted.style.transform = 'translateY(' + (1 - place) * 9 + 'px) scale(' + (0.98 + 0.02 * place) + ')';
  }
  // A copy of the word travels between two real keyboard actions. This overlay is an editorial cue.
  function bridge(t) {
    const a = unit(t, 4.59, 5.17),
      b = unit(t, 5.61, 6.41);
    const f = 1 - (1 - a) ** 3,
      g = b * b * (3 - 2 * b);
    const x = 447 + 48 * f - 459 * g;
    const y = 125 - 21 * f - 61 * g - 34 * Math.sin(Math.PI * g);
    carry.style.opacity = smooth(t, 4.51, 4.74) * (1 - smooth(t, 6.32, 6.57));
    carry.style.transform =
      'translate(' + x + 'px,' + y + 'px) scale(' + (1 + 0.1 * Math.sin(a * Math.PI) + 0.045 * g) + ')';
  }
  return { paintTip, paintMap, bridge };
};
