window.createFileAct = function (host) {
  const docs = [
    ['Ocean currents.pdf', 'Talks / Atlantic', 'PDF'],
    ['Ice shelves.pdf', 'Talks / Antarctica', 'PDF'],
    ['Polar systems.pdf', 'Talks / Arctic', 'PDF'],
  ];
  const folder = [
    ['Polar systems.key', 'Talks / Arctic', 'Presentation'],
    ['Polar systems — notes.md', 'Talks / Arctic', 'Markdown'],
    docs[2],
  ];
  const docIcon =
    '<svg class="icon" viewBox="0 0 24 24"><path d="M5 2h9l5 5v15H5zM14 2v6h5M9 13h6M9 17h4"/></svg>';
  const listings = (sel, files = docs) =>
    files
      .map(
        ([name, location, kind], i) =>
          '<div class="sp-files ' +
          (sel === i ? 'picked' : '') +
          '">' +
          docIcon +
          '<div>' +
          name +
          '<small>' +
          location +
          ' &nbsp;·&nbsp; ' +
          kind +
          '</small></div></div>',
      )
      .join('');
  const head = (app) =>
    '<div class="sp-head">' + glyph('magnify') + '<span class="sp-type"></span><em>' + app + '</em></div>';
  const foot = (label, action) => '<div class="sp-foot"><strong>' + label + '</strong>' + action + '</div>';
  const dest = (label, content) =>
    '<div class="sp-dest"><div class="sp-title"><i></i>' +
    label +
    '</div><div class="sp-body" id="sp-body">' +
    content +
    '</div></div>';
  const cue = (key, text) => (key ? '<b>' + key + '</b>' : '') + text;
  const scene = {
    title: 'Right file. Which folder?',
    blurb:
      'Filter the files in your search folders by type. Open the match, copy its path or reveal it in Finder.',
    route: 'Find · Local filters',
    poster: 5.75,
    background: dest('Arctic — Finder', '<div id="sp-finder">' + listings(2, folder) + '</div>'),
    foreground:
      head('Find') +
      '<div class="sp-content sp-picks"></div>' +
      foot('3 matches', '<b>↩</b> Open <b>⌘↩</b> Reveal <b>⌥⌘C</b> Copy path'),
    render(t, ui) {
      const sel = t < 2.9 ? 0 : t < 3.65 ? 1 : 2;
      ui.type.textContent = '/find'.slice(0, Math.floor(10 * t));
      if (t >= 0.7) ui.type.textContent = '/find kind:pdf';
      ui.result.style.opacity = ease(t, 0.8, 1.2);
      set(ui.result, listings(sel));
      ui.keys[1].classList.toggle('chosen', t >= 5.2);
      ui.body.style.padding = '0';
      return null;
    },
  };
  const ease = (t, a, b) => {
    const x = Math.min(1, Math.max(0, (t - a) / (b - a)));
    return x * x * (3 - 2 * x);
  };
  function set(el, value) {
    if (el._html !== value) {
      el.innerHTML = value;
      el._html = value;
    }
  }
  host.innerHTML =
    '<div class="sp-frame" aria-hidden="true">' +
    scene.background +
    '<div class="sp-window">' +
    scene.foreground +
    '</div><div class="sp-cue"></div></div>';
  host.firstElementChild.dataset.demo = 'find';
  host.firstElementChild.style.transform = 'translate(0,8px) scale(1.05556)';
  const q = (s) => host.querySelector(s);
  const ui = {
    pad: q('.sp-window'),
    dest: q('.sp-dest'),
    type: q('.sp-type'),
    result: q('.sp-content'),
    body: q('.sp-body'),
    cue: q('.sp-cue'),
    keys: q('.sp-foot').querySelectorAll('b'),
  };
  const draw = (t) => {
    const close = ease(t, 6.8, 7.18),
      open = ease(t, 0, 0.32);
    const full = open * (1 - close);
    ui.pad.style.opacity = full;
    ui.pad.style.transform = 'translateY(-50%) scale(' + (0.93 + 0.07 * full) + ')';
    ui.dest.style.filter = 'blur(' + full * 4 + 'px)';
    ui.dest.style.opacity = 1 - full;
    ui.dest.style.transform = 'translateY(-50%) scale(' + (1 - 0.07 * full) + ')';
    scene.render(t, ui);
  };
  return draw;
};
