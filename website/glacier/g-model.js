(() => {
  const activities = window.catalogue;
  const quick = {
    Tip: '/tip',
    Map: '/map',
    Ratio: '/ratio',
    QR: '/qr',
    Express: '/express',
    Regex: '/regex',
    Paper: '/paper',
    Characters: '/char',
    Translate: '/translate',
    'Quick Question': '/qq',
    Weather: '/weather',
    Stash: '/stash',
    Find: '/retrieve',
  };
  const data = Object.entries(activities).flatMap(([category, rows]) =>
    rows.map(([name, key, link, desc, input, output, note]) => ({
      name,
      key,
      link,
      desc,
      input,
      output,
      note,
      category,
      cmd: quick[name],
    })),
  );
  const example = $id('example');
  const escape = (s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  const choices = (labels, aria) =>
    '<div class="choices" role="group" aria-label="' +
    aria +
    '">' +
    labels.map((v, i) => '<button data-idx="' + i + '" aria-pressed="false">' + v + '</button>').join('') +
    '</div>';
  function bindChoices(container, change, initial = 0) {
    const btns = [...container.querySelectorAll('button[data-idx]')];
    const select = (idx) => {
      btns.forEach((b, i) => b.setAttribute('aria-pressed', idx === i));
      change(idx);
    };
    btns.forEach((b, i) => {
      b.onclick = () => select(i);
      b.onkeydown = (e) => {
        if (!['ArrowLeft', 'ArrowRight'].includes(e.key)) return;
        e.preventDefault();
        const next = btns[(i + (e.key === 'ArrowRight' ? 1 : -1) + btns.length) % btns.length];
        next.focus();
        next.click();
      };
    });
    select(initial);
  }
  function motion(el) {
    if (reduceMotion.matches) return;
    el.animate(
      [
        { opacity: 0.16, translate: '0 7px' },
        { opacity: 1, translate: '0 0' },
      ],
      { duration: 280, easing: 'ease-out' },
    );
  }
  const quickDemo = {
    Tip() {
      const clues = [
        [
          'Memory',
          'everyone remembers it wrong',
          'Mandela effect',
          'When people share the same mistaken memory.',
          'false memory, misquote, collective memory',
        ],
        [
          'Rain',
          'smell after rain on dry ground',
          'petrichor',
          'The smell of rain falling on dry soil.',
          'earthy scent, damp soil, rain',
        ],
        [
          'Books',
          'book summary thing back',
          'blurb',
          'A short description on a book cover.',
          'synopsis, jacket copy, back cover',
        ],
        [
          'Languages',
          'looking forward to it one word auf Deutsch',
          'Vorfreude',
          'The pleasure of anticipating something good.',
          'Erwartung, Freude, Spannung',
        ],
      ];
      example.innerHTML =
        '<div id="tipChoices">' +
        choices(
          clues.map((c) => c[0]),
          'Tip examples',
        ) +
        '<div aria-live="polite" class="tip-match"></div></div>';
      const match = example.querySelector('.tip-match');
      bindChoices(example, (i) => {
        const [, clue, word, meaning, others] = clues[i];
        match.innerHTML =
          '<div class="map-input">“' +
          clue +
          '”</div><div class="tip-pick"><strong>' +
          word +
          '</strong><span>' +
          meaning +
          '</span></div><div class="map-note"><b>Other guesses</b> ' +
          others +
          '</div>';
        motion(match);
      });
    },
    Map() {
      const forms = Object.keys(mapForms);
      example.innerHTML =
        choices(
          forms.map((f) => f[0].toUpperCase() + f.slice(1)),
          'Diagram type',
        ) + '<div class="diagram" aria-live="polite"></div>';
      const view = example.lastElementChild;
      bindChoices(example, (i) => {
        const f = mapForms[forms[i]];
        view.innerHTML =
          '<div class="map-input">' +
          f.input +
          ' <em>as ' +
          forms[i] +
          '</em></div><svg class="vs-gfx" role="img" aria-label="' +
          f.description +
          '" viewBox="0 0 620 280">' +
          f.drawing +
          '</svg><div class="map-note"><b>Leaves out</b> ' +
          f.limit +
          '</div>';
        motion(view);
      });
    },
    'Concept Lens'() {
      const nodes = [
        [310, 40, 'Collection'],
        [310, 145, 'Archive'],
        [192, 252, 'Digital archive'],
        [428, 252, 'Photo archive'],
        [95, 145, 'Library'],
        [525, 145, 'Backup'],
      ];
      example.innerHTML =
        '<div class="map-input">archive</div><svg class="vs-gfx" role="img" aria-label="Collection is broader. Photo and digital archives are narrower. A library and a backup are near misses." viewBox="0 0 620 294"><path class="vs-gfx-line" d="M310 65V121 M310 169V198H192V230M310 198H428V230"/><path class="vs-gfx-dash" d="M180 145h45M395 145h45"/>' +
        nodes
          .map(
            ([x, y, l], i) =>
              '<rect x="' +
              (x - 85) +
              '" y="' +
              (y - 23) +
              '" width="170" height="46" rx="10" class="vs-gfx-' +
              (i === 1 ? 'core' : 'node') +
              '"/><text x="' +
              x +
              '" y="' +
              (y + 6) +
              '" class="vs-gfx-' +
              (i === 1 ? 'core-' : '') +
              'text" text-anchor="middle">' +
              l +
              '</text>',
          )
          .join('') +
        '</svg><div class="map-note"><b>Near misses</b> Library and backup</div>';
    },
    Regex() {
      example.innerHTML =
        '<code class="map-input">^\\d{4}-\\d{2}-\\d{2}$</code><svg class="vs-gfx" role="img" aria-label="Four digits, a hyphen, two digits, a hyphen and two digits" viewBox="0 0 620 116"><path d="M12 58H608" class="vs-gfx-line"/>' +
        [4, 2, 2]
          .map(
            (n, i) =>
              '<rect class="vs-gfx-node" x="' +
              (38 + 207 * i) +
              '" y="33" width="131" height="50" rx="24"/><text x="' +
              (103 + 207 * i) +
              '" y="65" text-anchor="middle" class="vs-gfx-text">Digit × ' +
              n +
              '</text>',
          )
          .join('') +
        [207, 414]
          .map(
            (x) =>
              '<circle class="vs-gfx-core" cx="' +
              x +
              '" cy="58" r="17"/><text class="vs-gfx-core-text" text-anchor="middle" x="' +
              x +
              '" y="64">–</text>',
          )
          .join('') +
        '</svg><label class="trial">Test the pattern<input type="text" id="sample" spellcheck="false" maxlength="60" value="2026-99-99"><output id="verdict" aria-live="polite"></output></label>';
      const input = $id('sample'),
        out = $id('verdict');
      input.oninput = () => {
        const match = /^\d{4}-\d{2}-\d{2}$/.test(input.value);
        out.className = match ? 'ok' : 'fail';
        out.textContent = match ? '✓ Matches the shape' : '× No match';
      };
      input.oninput();
    },
    Express() {
      const variants = [
        'I’m afraid that won’t work for me.',
        'Could we find another way?',
        'That’s a firm no from me.',
      ];
      example.innerHTML =
        '<div class="map-input">I cannot agree to that.</div><div class="word-options">' +
        variants
          .map((v, i) => '<button aria-pressed="false" data-idx="' + i + '">' + v + '</button>')
          .join('') +
        '</div><p class="map-note" aria-live="polite"></p>';
      bindChoices(example, (i) => {
        example.lastElementChild.textContent = [
          'Polite and direct. Softens the refusal.',
          'Collaborative. Invites an alternative.',
          'Firm. Closes the discussion.',
        ][i];
      });
    },
    Ratio() {
      const ratios = [
        [1, 1],
        [4, 3],
        [16, 9],
        [21, 9],
      ];
      example.innerHTML =
        choices(
          ratios.map((pair) => pair.join('∶')),
          'Aspect ratio',
        ) +
        '<div class="ratio-sample"><div id="size-shape"></div><output id="size-out"></output></div><label class="width-slider">Width in pixels <input id="width-px" min="320" max="2560" value="1200" step="16" type="range"></label>';
      const slider = $id('width-px');
      let idx = 2;
      function draw() {
        const [x, y] = ratios[idx];
        const w = Number(slider.value),
          h = Math.round((w * y) / x);
        const box = $id('size-shape');
        box.style.width = (((0.64 + (0.36 * w) / 2560) * x) / y) * 5.2 + 'em';
        box.style.height = (0.64 + (0.36 * w) / 2560) * 5.2 + 'em';
        box.textContent = x + '∶' + y;
        $id('size-out').textContent = w + ' × ' + h;
      }
      slider.oninput = draw;
      bindChoices(
        example,
        (i) => {
          idx = i;
          draw();
        },
        idx,
      );
    },
    Launch() {
      const labels = ['Finder', 'Safari', 'Mail', 'Notes'];
      example.innerHTML =
        '<div class="app-keys">' +
        labels
          .map(
            (n, i) =>
              '<button data-idx="' +
              i +
              '" aria-pressed="false"><kbd>' +
              'QWAS'[i] +
              '</kbd>' +
              n +
              '</button>',
          )
          .join('') +
        '</div><div class="map-note" aria-live="polite"></div>';
      bindChoices(
        example,
        (i) =>
          (example.lastElementChild.textContent = '“' + 'QWAS'[i] + '” brings ' + labels[i] + ' forward.'),
      );
      example.firstChild.addEventListener('keydown', (e) => {
        const i = 'qwas'.indexOf(e.key.toLowerCase());
        if (i >= 0 && e.key.length === 1 && !e.metaKey && !e.ctrlKey) {
          e.preventDefault();
          const btn = example.firstChild.children[i];
          btn.focus();
          btn.click();
        }
      });
    },
    Paper() {
      const formats = ['Citation + DOI', 'Citation', 'DOI', 'BibTeX'];
      const doi = '10.1080/01621459.1984.10478080';
      const text =
        'Cleveland, W. S., & McGill, R. (1984). Graphical Perception: Theory, Experimentation, and Application to the Development of Graphical Methods. Journal of the American Statistical Association, 79(387), 531–554.';
      const bib =
        '@article{cleveland1984graphical,\n  author = {Cleveland, William S. and McGill, Robert},\n  title = {Graphical Perception: Theory, Experimentation, and Application to the Development of Graphical Methods},\n  journal = {Journal of the American Statistical Association},\n  year = {1984}, volume = {79}, number = {387},\n  pages = {531--554}, doi = {' +
        doi +
        '}\n}';
      example.innerHTML =
        '<div class="map-input">Cleveland McGill 1984</div>' +
        choices(formats, 'Citation format') +
        '<div id="reference" aria-live="polite"></div><a class="source" target="_blank" rel="noopener" href="https://doi.org/' +
        doi +
        '">View paper ' +
        glyph('out') +
        '</a>';
      bindChoices(example, (i) => {
        const el = $id('reference');
        el.textContent = [text + ' https://doi.org/' + doi, text, 'https://doi.org/' + doi, bib][i];
        el.classList.toggle('mono', i === 3);
        motion(el);
      });
    },
    QR() {
      example.innerHTML =
        '<div class="map-input">https://doi.org/10.1080/01621459.1984.10478080</div><img class="qr-code" src="assets/paper-doi.svg" alt="QR code for Cleveland and McGill’s Graphical Perception">';
    },
  };
  const keyMarkup = (key) =>
    key.includes('⇥') ? '<kbd>' + key.slice(0, 2) + '</kbd> <kbd>Tab</kbd>' : '<kbd>' + key + '</kbd>';
  window.toolsModel = { data, activities, quickDemo, escape, keyMarkup, choices, bindChoices, motion };
})();
