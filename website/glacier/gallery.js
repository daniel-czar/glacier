(() => {
  const { data, activities, escape, keyMarkup, quickDemo } = toolsModel;
  const slug = (s) =>
    s
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/-$/, '');
  const catalogue = new Map();
  const byName = new Map();
  const keywords = {
    Tip: 'tip of my tongue remember forgotten forgot lost missing recall word blank reverse dictionary term smell rain petrichor',
    Paper: 'academic research references bibliography cite citations author journal DOI',
    Stance: 'email difficult reply respond decline tone priority decide how to say no',
    Map: 'diagram diagrams mind map mindmap draw sketch visualise flowchart tree visual mental model',
    Collect: 'multiple clips clipboard copy batch paste all selections snippets together',
    'Clipboard History': 'clipboard retrieve copied earlier copy undo past',
    Stash: 'save favourite reusable text snippets',
    Ratio: 'resize proportions sizes images width height dimensions pixels',
    Span: 'calendar date days months weeks between since offset add subtract dates',
    Regex: 'regular expression pattern match matches validation',
    Express: 'rephrase rewrite wording tone polite',
    Find: 'locate search files folders documents',
    'Equalize Clipboard': 'clean pasted text remove line breaks',
  };
  const groups = Object.keys(activities);
  const routes = { local: 'On this Mac', model: 'Model', online: 'Online', optional: 'Local + optional AI' };
  const films = {
    Stance: 'demo',
    Email: 'demo',
    Tip: 'tip',
    Map: 'tip-map',
    Paper: 'paper-qr',
    QR: 'paper-qr',
    Find: 'find-file',
    Collect: 'collect',
  };
  const filmNames = {
    demo: 'Stance → Email',
    tip: 'Tip in Messages',
    'tip-map': 'Tip → Map',
    'paper-qr': 'Paper → QR',
    'find-file': 'Find → Finder',
    collect: 'Collect in Notes',
  };
  // Describe a useful connection when the two examples belong to the same task.
  const connections = {
    Tip: 'See where the word fits with Concept Lens',
    Map: 'Compare ideas with Concept Lens',
    Paper: 'Turn the DOI link into a QR code',
    QR: 'Find the DOI with Paper',
    Stance: 'Draft the reply with Email',
    Email: 'Weigh your options with Stance',
    Message: 'Trim the draft with Shorter',
    Structure: 'Develop a point with Expand',
    Expand: 'Organise the draft with Structure',
    Translate: 'Adjust the tone with Express',
    Express: 'Translate your phrasing',
    'URL Slug': 'Make a QR code for the page',
    Find: 'Reveal the file in Finder',
    Collect: 'Keep a snippet for later with Stash',
    'Clipboard History': 'Save several clips in order with Collect',
    'Pin Help': 'Change shortcuts in Settings',
    Settings: 'Keep shortcuts visible with Pin Help',
  };
  for (const item of data) {
    const [label, extra, other] = galleryCopy[item.name];
    Object.assign(item, { id: slug(item.name), label, extra, other, kind: groups.indexOf(item.category) });
    catalogue.set(item.id, item);
    byName.set(item.name, item);
  }
  const shortcuts = (tool) => '<span class="g-keys">' + keyMarkup(tool.key) + '</span>';
  function tile(tool, where = '') {
    const { name, id, label, kind } = tool;
    return (
      '<a class="g-tile tone-' +
      kind +
      '" href="' +
      where +
      '#' +
      id +
      '" data-tool="' +
      id +
      '"><div class="plate-bg">' +
      makeSpecimen(name) +
      '</div><div class="g-tile-text"><b>' +
      name +
      '</b>' +
      shortcuts(tool) +
      '</div><p>' +
      escape(label) +
      '</p></a>'
    );
  }
  if ($id('samples')) {
    $id('samples').innerHTML = ['Launch', 'Ratio', 'Express']
      .map((name) => tile(byName.get(name), '/gallery'))
      .join('');
    const chapter = { collect: 2 }[location.hash.slice(1)];
    if (chapter === 2) window.collectPlayer.start();
    return;
  }
  const priority = [
    'Tip',
    'Map',
    'Paper',
    'Collect',
    'Stance',
    'Ratio',
    'Express',
    'Launch',
    'Regex',
    'Clipboard History',
    'Find',
    'QR',
    'Span',
    'Translate',
    'Concept Lens',
  ];
  const ordered = [...priority.map((n) => byName.get(n)), ...data.filter((t) => !priority.includes(t.name))];
  const grid = $id('entries'),
    query = $id('lookup'),
    activity = $id('group'),
    connection = $id('route');
  const modal = $id('toolView'),
    example = $id('example');
  const params = new URLSearchParams(location.search);
  const categories = $id('categories');
  const allGroups = ['', ...groups];
  const catSlug = (s) => (s ? slug(s) : '');
  const names = { 'Everyday tools': 'Everyday tasks', Personalise: 'Settings & help' };
  categories.innerHTML = allGroups
    .map((name) => {
      const value = catSlug(name),
        label = names[name] || name || 'Everything';
      if (value) activity.add(new Option(label, value));
      return (
        '<button data-kind="' +
        value +
        '" aria-pressed="false"><span>' +
        label +
        '</span><small>' +
        data.filter((t) => !name || t.category === name).length +
        '</small></button>'
      );
    })
    .join('');
  for (const [key, name] of Object.entries(routes))
    connection.add(new Option(name === 'Model' ? 'Uses a model' : name, key));
  activity.value = allGroups.map(catSlug).includes(params.get('activity')) ? params.get('activity') : '';
  connection.value = Object.hasOwn(routes, params.get('connection')) ? params.get('connection') : '';
  query.value = params.get('q') || '';
  let matches = [];
  const setURL = () => {
    if (location.protocol === 'file:') return;
    const url = new URL(location.href);
    const filters = { q: query.value, activity: activity.value, connection: connection.value };
    for (const [k, v] of Object.entries(filters)) {
      if (v) url.searchParams.set(k, v);
      else url.searchParams.delete(k);
    }
    history.replaceState(null, '', url);
  };
  function render() {
    const term = query.value.toLowerCase().trim();
    const words = term.split(/\s+/);
    const meaningful = words.filter((x) => !/^(a|an|the|of|my|to|is|i|how|do|can|for)$/.test(x));
    const tokens = meaningful.length ? meaningful : words;
    const match = (t) =>
      [
        t.name,
        t.key,
        t.cmd,
        t.label,
        t.desc,
        t.input,
        t.output,
        t.category,
        names[t.category],
        t.note,
        t.extra,
        keywords[t.name],
      ]
        .join(' ')
        .toLowerCase();
    const relevance = (t) => {
      if ([t.name, t.cmd || '', t.key.split(' ')[0]].some((x) => x.toLowerCase() === term)) return 0;
      if (t.name.toLowerCase().startsWith(term)) return 1;
      const task = [t.label, t.name, keywords[t.name]].join(' ').toLowerCase();
      return task.includes(term) ? 2 : tokens.every((x) => task.includes(x)) ? 3 : 4;
    };
    matches = ordered.filter(
      (t) =>
        (!activity.value || catSlug(t.category) === activity.value) &&
        (!connection.value || t.link === routes[connection.value]) &&
        (!term || tokens.every((x) => match(t).includes(x))),
    );
    if (term) matches.sort((a, b) => relevance(a) - relevance(b));
    grid.innerHTML = matches.map((t) => tile(t)).join('');
    const active = !!(term || activity.value || connection.value);
    $id('reset').hidden = !active;
    $id('matches').textContent = active
      ? matches.length + (matches.length === 1 ? ' example' : ' examples')
      : 'All ' + data.length + ' examples';
    $id('empty').hidden = !!matches.length;
    grid.hidden = !matches.length;
    categories
      .querySelectorAll('button')
      .forEach((b) => b.setAttribute('aria-pressed', activity.value === b.dataset.kind));
    setURL();
  }
  function returnToStart() {
    if ($id('matches').getBoundingClientRect().top < 42)
      $id('entries').scrollIntoView({ block: 'start', behavior: 'instant' });
  }
  function changeGroup() {
    render();
    returnToStart();
  }
  categories.onclick = (e) => {
    const target = e.target.closest('button');
    if (target) {
      activity.value = target.dataset.kind;
      changeGroup();
    }
  };
  activity.onchange = connection.onchange = changeGroup;
  query.oninput = render;
  query.onkeydown = (e) => {
    if (matches.length && ['Enter', 'ArrowDown'].includes(e.key)) {
      e.preventDefault();
      if (e.key === 'Enter') grid.firstElementChild.click();
      else grid.firstElementChild.focus();
    }
  };
  $id('reset').onclick = $id('clear').onclick = () => {
    activity.value = connection.value = query.value = '';
    render();
    query.focus();
  };
  document.addEventListener('keydown', (e) => {
    if (
      e.key === '/' &&
      !modal.open &&
      !e.metaKey &&
      !e.ctrlKey &&
      !e.altKey &&
      !e.target.matches('input,textarea,select')
    ) {
      e.preventDefault();
      query.focus();
      query.select();
    }
  });
  const baseTitle = document.title;
  let previousFocus;
  function show(entry) {
    const { name, category, key, cmd, desc, link, note, input, output, extra, other } = entry;
    $id('categoryName').textContent = (names[category] || category) + '   ·   Example';
    $id('toolName').textContent = name;
    $id('shortcuts').innerHTML = keyMarkup(key) + (cmd ? ' <span>or</span> <kbd>' + cmd + '</kbd>' : '');
    $id('toolDesc').textContent = desc;
    $id('extra').textContent = extra;
    $id('note').textContent = note;
    $id('connectionName').textContent = link === 'Model' ? 'Uses your model' : link;
    const demo = films[name];
    const play = demo
      ? '<a href="/#' + demo + '">Watch ' + filmNames[demo] + ' ' + glyph('next') + '</a>'
      : '';
    const related = connections[name] || 'Related · ' + other;
    $id('other').innerHTML =
      play + '<a href="#' + slug(other) + '">' + escape(related) + ' ' + glyph('next') + '</a>';
    document.title = name + ' · Glacier for Mac';
    example.replaceChildren();
    if (quickDemo[name]) quickDemo[name]();
    else
      example.innerHTML =
        '<div class="map-input">' +
        escape(input) +
        '</div><div class="result-line"><span>Example result</span><p>' +
        escape(output) +
        '</p></div>';
    if (!modal.open) {
      previousFocus = document.activeElement;
      modal.showModal();
      document.documentElement.classList.add('showing-tool');
    }
    modal.scrollTop = 0;
    $id('gClose').focus({ preventScroll: true });
  }
  function dismiss() {
    if (modal.open) modal.close();
    document.documentElement.classList.remove('showing-tool');
    document.title = baseTitle;
    if (previousFocus?.isConnected) previousFocus.focus({ preventScroll: true });
  }
  function followHash() {
    const selected = catalogue.get(location.hash.slice(1));
    if (selected) show(selected);
    else if (modal.open) dismiss();
  }
  function close() {
    if (location.hash) {
      try {
        history.replaceState(null, '', location.href.split('#')[0]);
      } catch {
        location.hash = '';
      }
    }
    dismiss();
  }
  modal.oncancel = (e) => {
    e.preventDefault();
    close();
  };
  modal.onclick = (e) => {
    if (e.target === modal) {
      const b = modal.getBoundingClientRect();
      if (e.clientX < b.left || e.clientX > b.right || e.clientY < b.top || e.clientY > b.bottom) close();
    }
  };
  $id('gClose').onclick = close;
  window.addEventListener('hashchange', followHash);
  render();
  followHash();
})();
