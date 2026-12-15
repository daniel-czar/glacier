// Small, static specimens of each task. The details view uses the full example renderer.
(() => {
  const ink = '#102e4c',
    blue = '#1264b1',
    muted = '#57738b',
    jade = '#0c716b';
  const esc = toolsModel.escape;
  const r = (x, y, w, h, fill = '#fff', radius = 8, stroke = 'none') =>
    '<rect x="' +
    x +
    '" y="' +
    y +
    '" width="' +
    w +
    '" height="' +
    h +
    '" rx="' +
    radius +
    '" fill="' +
    fill +
    '" stroke="' +
    stroke +
    '"/>';
  const t = (x, y, text, size = 15, weight = 530, fill = ink, anchor = 'start', font = 'Inter, system-ui') =>
    '<text x="' +
    x +
    '" y="' +
    y +
    '" font-size="' +
    size +
    '" font-weight="' +
    weight +
    '" font-family="' +
    font +
    '" fill="' +
    fill +
    '" text-anchor="' +
    anchor +
    '" letter-spacing="-.02em">' +
    esc(text) +
    '</text>';
  const mid = (y, txt, size, w, c) => t(160, y, txt, size, w, c, 'middle');
  const line = (d, stroke = '#91aabd', w = 1.5, extra = '') =>
    '<path d="' +
    d +
    '" stroke="' +
    stroke +
    '" stroke-linecap="round" stroke-linejoin="round" stroke-width="' +
    w +
    '" fill="none" ' +
    extra +
    '/>';
  const circle = (cx, cy, rad, fill) =>
    '<circle cx="' + cx + '" cy="' + cy + '" r="' + rad + '" fill="' + fill + '"/>';
  const plate = (content, x = 29, y = 28, w = 262, h = 100) =>
    '<g class="specimen">' + r(x, y, w, h, '#ffffffef', 13, '#fff') + content + '</g>';
  const node = (x, y, w, name, on = false) =>
    r(x, y, w, 26, on ? ink : '#ffffff', 7, '#92afc9') +
    t(x + w / 2, y + 17, name, 12.5, 560, on ? 'white' : ink, 'middle');
  const filterIcon = line('M47 48L42 43M43 40a6 6 0 1 1-12 0 6 6 0 0 1 12 0', blue, 2);
  const badge = (x, y, name, w = 50) =>
    r(x, y, w, 19, '#d7f0ed', 10) + t(x + w / 2, y + 13, name, 10.75, 640, jade, 'middle');
  const simple = (prompt, value, tag, mono = false) =>
    plate(
      t(46, 57, prompt, 13.2, 470, muted) +
        badge(269 - Math.max(36, tag.length * 6.6 + 16), 42, tag, Math.max(36, tag.length * 6.6 + 16)) +
        line('M30 73H290', '#dce6ef', 1) +
        t(
          46,
          106,
          value,
          value.length > 21 ? 14.1 : value.length > 15 ? 17 : 23,
          580,
          ink,
          'start',
          mono ? 'Menlo,monospace' : 'Inter,system-ui',
        ),
    );
  const numbered = (items, selected = 1, prefix = '') =>
    plate(
      items
        .map((val, i) => {
          const y = 25 + i * 36,
            on = i === selected;
          return (
            (on ? r(39, y, 242, 34, '#d8ecff', 7) : '') +
            circle(58, y + 17, 10, on ? '#136bc0' : '#e6f0fa') +
            t(58, y + 21, prefix || String(i + 1), 11.5, 600, on ? 'white' : '#2e648c', 'middle') +
            t(78, y + 22, val, 13.4, 540)
          );
        })
        .join(''),
      29,
      16,
      262,
      126,
    );
  const page = (heading, top, body) =>
    plate(
      t(44, 49, heading, 11.3, 630, blue) +
        t(44, 75, top, 16, 620) +
        t(44, 98, body, 13.5, 450, muted) +
        line('M44 114h161M44 124h107', '#c6d6e5', 3),
      27,
      21,
      266,
      119,
    );
  const command = (a, b) =>
    plate(
      circle(50, 41, 4, '#ff746d') +
        circle(63, 41, 4, '#ffc237') +
        circle(76, 41, 4, '#5bce92') +
        t(48, 78, a, 13, 500, '#c9dded', 'start', 'Menlo,monospace') +
        t(48, 108, b, 15, 500, '#85eff1', 'start', 'Menlo,monospace'),
      29,
      22,
      262,
      113,
    )
      .replace('#ffffffef', '#153452')
      .replace('stroke="#fff"', 'stroke="#19354e"');
  const files = (name, action, folder = false) =>
    plate(
      (folder
        ? '<path d="M47 63h19l7 6h24v34H47Z" fill="#68b5ed"/>' + r(47, 73, 50, 31, '#94d4fa', 3)
        : r(55, 56, 36, 49, '#eef6fd', 5, '#9cc1e0') + line('M62 69h20M62 78h20M62 87h12', blue, 1.7)) +
        t(113, 76, name, 15.2, 600) +
        t(113, 96, action, 13, 480, muted),
    );
  const switchRow = (a, b, c) =>
    plate(
      [a, b, c]
        .map(
          (s, i) =>
            t(49, 47 + i * 35, s, 14, 500) +
            r(235, 34 + i * 35, 34, 19, i === 1 ? '#b8c5d3' : '#1481e6', 11) +
            circle(i === 1 ? 245 : 259, 43.5 + i * 35, 7.3, 'white'),
        )
        .join(''),
      29,
      17,
      262,
      122,
    );
  const glyph = (name, value) => mid(94, value, 51, 530, blue) + mid(125, name, 13, 560, ink);
  const mapTree =
    line('M160 53v25M60 100V78H260V100M160 78v22', '#457ba2', 1.8) +
    node(99, 28, 122, 'Useful library', true) +
    node(15, 100, 90, 'Access') +
    node(114, 100, 92, 'Discovery') +
    node(215, 100, 90, 'Care');
  const samples = {
    Map: mapTree,
    Tip: plate(
      t(43, 54, 'everyone remembers it wrong', 13.5, 460) +
        line('M30 69h260', '#dce5f1', 1) +
        r(41, 81, 238, 37, '#d6ebff', 7) +
        t(53, 105, 'Mandela effect', 16.5, 620, '#0c4f8d') +
        t(258, 105, '↩', 16, 550, blue, 'middle'),
      29,
      25,
      262,
      105,
    ),
    'Concept Lens':
      line('M160 44v66M160 102H85v10M160 102h75v10') +
      line('M106 73H29M214 73h74', blue, 1.4, 'stroke-dasharray="4 5"') +
      node(104, 12, 112, 'Collection') +
      node(106, 60, 108, 'Archive', true) +
      node(29, 111, 113, 'Digital archive') +
      node(172, 111, 125, 'Photo archive'),
    Regex:
      mid(43, '^\\d{4}-\\d{2}-\\d{2}$', 18, 540, ink) +
      line('M20 85H300') +
      [0, 1, 2].map((j, i) => node(29 + i * 96, 72, 70, 'Digit × ' + (i ? 2 : 4), i === 0)).join('') +
      mid(128, '✓   2026-99-99 matches the shape', 13, 570, jade),
    Express: numbered([
      'I’m afraid that won’t work.',
      'Could we find another way?',
      'That’s a firm no from me.',
    ]),
    Stance: numbered(['Review, rewrite and send', 'Review only', 'Decline the request']),
    Email: page('FROM MAIL    /    REPLY', 'Hi Mira,', 'I can take a look this afternoon.'),
    Message:
      r(32, 34, 166, 35, 'white', 18) +
      t(49, 57, 'Are you on your way?', 14, 500) +
      r(102, 83, 187, 39, '#137fe3', 20) +
      t(118, 108, 'I’m ten minutes away.', 15, 540, 'white'),
    'Quick Question': simple('What’s a memoir?', 'A personal account', 'Ask'),
    Structure: numbered(['The problem', 'A way to see it', 'Questions to explore'], 1),
    Expand: page('STARTING POINT', 'A place to sit', 'Think about waiting for a bus…'),
    Shorter: simple('Meeting this week', 'Does Friday work for you?', 'Shorter'),
    'URL Slug': simple('The changing Arctic', 'the-changing-arctic', 'Slug', true),
    Paper: plate(
      t(46, 44, 'Cleveland McGill 1984', 13.7, 480, muted) +
        badge(227, 30, 'Paper') +
        line('M30 58H290', '#dce6ef', 1) +
        t(46, 83, 'Graphical Perception', 17, 620) +
        t(46, 103, 'W. S. Cleveland & R. McGill', 13, 470, muted) +
        t(46, 127, 'Citation     DOI     BibTeX', 12.6, 580, blue),
      29,
      16,
      262,
      125,
    ),
    Translate: simple('Das ist mir egal.', 'I don’t mind.', 'DE → EN'),
    Meaning: page('MEANING', 'Provenance', 'Where something came from.'),
    Pronunciation:
      mid(46, 'schedule', 23, 620, ink) +
      Array.from({ length: 34 }, (_, i) => {
        const a = 5 + 39 * (0.48 + 0.45 * Math.sin(i * 0.88)) * Math.sin(i * 0.095);
        return r(43 + i * 7, 87 - a / 2, 4, a, i < 19 ? blue : '#b2cfe7', 2);
      }).join('') +
      mid(132, 'UK     ·     US', 13, 600, muted),
    'Browser search': plate(
      filterIcon + t(62, 45, 'Arctic sea ice extent', 15, 500) + t(258, 47, '↗', 18, 600, blue),
      23,
      14,
      274,
      53,
    ).replace('class="specimen"', 'class="specimen" transform="translate(0 37)"'),
    Launch: [
      ['Finder', 'Q'],
      ['Safari', 'W'],
      ['Mail', 'A'],
      ['Notes', 'S'],
    ]
      .map(([n, k], i) => {
        const x = (i % 2) * 130 + 28,
          y = 23 + Math.floor(i / 2) * 58;
        return (
          r(x, y, 122, 50, i === 1 ? '#165897' : '#fff', 10) +
          r(x + 10, y + 11, 28, 28, i === 1 ? '#ffffff30' : '#e3effb', 6) +
          t(x + 24, y + 30, k, 14, 620, i === 1 ? 'white' : blue, 'middle') +
          t(x + 48, y + 31, n, 15, 520, i === 1 ? 'white' : ink)
        );
      })
      .join(''),
    Launcher: simple('prev', 'Preview', 'Application'),
    Find: numbered(['Ocean currents.pdf', 'Ice shelves.pdf', 'Polar systems.pdf'], 2),
    Open: files('Briefing.pdf', 'Open in Preview'),
    Reveal: files('Talks / Arctic', 'Reveal in Finder', true),
    'Copy Path': simple('Copy Path', '~/Talks/Arctic/notes.md', 'Finder', true),
    'Terminal Here': command('~/Talks/Arctic', '❯  ▏'),
    'Jump to Root': files('Glacier', 'Project folder', true),
    'Gather Files': files('2 files ready', 'Notes + programme', true),
    'Open in Editor': files('Speaker notes', 'Open in TextEdit'),
    Collect: numbered(['Jazz in the park', 'Saturday at 4 pm', 'Meet by the bandstand'], 2),
    'Clipboard History': numbered(['notes.md', 'https://example.org', 'Saturday, 4 pm'], 0, '↵'),
    Stash: numbered(['Venue directions', 'Friday’s guest lecture', 'Reading list'], 1),
    Capture: page('QUICK CAPTURE', 'A thought for later', 'Lead with the ice diagram.'),
    Workspace: numbered(['Proposal review', 'Review only', 'Draft reply'], 2),
    'Markdown Fence': command('~~~ swift', 'let day = "Friday"').replace(
      '~~~',
      String.fromCharCode(96).repeat(3),
    ),
    'Equalize Clipboard': simple('Wrapped path', '~/Talks/Arctic/outline.md', 'Join', true),
    Ratio:
      r(38, 40, 130, 73, '#ffffffbc', 1, '#2976a9') +
      t(103, 83, '16∶9', 20, 560, blue, 'middle') +
      t(184, 75, '1200 × 675', 18, 620) +
      t(184, 96, 'Width × height', 12.5, 460, muted) +
      line('M38 31v-5m0 2h130m0-2v5M38 122v5m0-2h130m0-2v5', '#5888ac', 1),
    Calculator: mid(57, '18 × 24', 21, 480, muted) + mid(111, '432', 48, 620, ink),
    Span: plate(
      t(49, 57, '5 months after 19 Oct 2026', 15, 500, muted) +
        line('M30 72h260', '#d3e2ef', 1) +
        t(49, 106, '19 March 2027', 23, 610, ink),
    ),
    QR:
      r(98, 16, 124, 124, 'white', 10) +
      '<image href="assets/paper-doi.svg" x="112" y="30" width="96" height="96"/>',
    Characters: glyph('U+2191   ·   Upwards arrow', '↑'),
    Emoji: mid(94, '🏔️   ⛰️   🗻', 39, 480),
    Weather:
      circle(95, 75, 21, '#edae39') +
      Array.from(
        { length: 8 },
        (_, i) =>
          '<path d="M95 45V36" transform="rotate(' +
          45 * i +
          ' 95 75)" stroke="#edae39" stroke-width="4" stroke-linecap="round"/>',
      ).join('') +
      t(151, 86, '17°', 46, 610) +
      t(151, 109, 'Lisbon  ·  Clear', 14, 540, muted),
    Recall: command('largest files first', '❯  ls -lhS'),
    'Pin Help': glyph('Keyboard shortcuts', '⌘   ⌥   ⇧'),
    Settings: switchRow('Launch at login', 'Clipboard history', 'Local search'),
    'Model settings': numbered(['Express', 'Concept Lens', 'Map'], 1, '↳'),
    'Local models': simple('/email /offline', 'Local model', 'This run'),
  };
  window.makeSpecimen = (name) => {
    if (!samples[name]) throw Error('Missing gallery illustration for ' + name);
    return (
      '<svg aria-hidden="true" focusable="false" class="g-plate" viewBox="0 0 320 156" preserveAspectRatio="xMidYMid meet">' +
      samples[name] +
      '</svg>'
    );
  };
})();
