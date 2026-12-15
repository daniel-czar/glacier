/* A DOI travels from the Paper result into QR, then onto a reading sheet.
   The vector encodes the displayed URL with a four-module quiet zone. */
(() => {
  const link = 'https://doi.org/10.1080/01621459.1984.10478080';
  const query = 'Cleveland McGill 1984';
  const formats = ['Citation + DOI', 'Citation', 'DOI', 'BibTeX'];
  const svg = '<img class="pq-code" src="assets/paper-doi.svg" alt="" width="246" height="246">';
  const loupe =
    '<svg width="29" height="29" viewBox="0 0 24 24" fill="none" stroke="#47647f" stroke-linecap="round" stroke-width="2.1"><circle cx="10.5" cy="10.5" r="7.5"/><path d="m16 16 6 6"/></svg>';
  const styles = `
    .pq-act { position:absolute; inset:0; color:#0a2945; font:500 26px/1.3 Inter,system-ui,sans-serif; text-align:left; letter-spacing:-.03em; pointer-events:none; user-select:none }
    .pq-act * { box-sizing:border-box }
    .pq-act .pq-window { position:absolute; left:22px; top:32px; width:716px; height:426px; border-radius:23px; border:1px solid #ffffffee; overflow:hidden; background:linear-gradient(124deg,#fdfeff,#eaf5fe); box-shadow:0 24px 58px -16px #0111248a,0 0 0 1px #13325427 }
    .pq-act .pq-bar,.pq-act .pq-head,.pq-act .pq-foot,.pq-act .pq-meta,.pq-act .pq-mast,.pq-act .pq-formats {display:flex; align-items:center}
    .pq-act .pq-sheet { background:#fffef9; width:680px; left:40px }
    .pq-act .pq-bar { height:53px; justify-content:center; font-size:21px; font-weight:550; color:#44566a; background:linear-gradient(white,#f3f5f7); border-bottom:1px solid #dfe4e9 }
    .pq-act .pq-bar i {position:absolute; left:22px; width:14px; height:14px; border-radius:50%; background:#ff635c; box-shadow:23px 0 #ffbe34,46px 0 #28c841}
    .pq-act .pq-mast { margin:24px 34px 0; padding-bottom:14px; border-bottom:2px solid #1343aa; justify-content:space-between; color:#1343aa; font-weight:640; font-size:25px }
    .pq-act .pq-mast span {font-size:20px; letter-spacing:.03em; font-weight:570}
    .pq-act .pq-page { position:absolute; left:34px; top:153px; font-size:24px; font-weight:480; color:#364e6a; line-height:1.45 }
    .pq-act .pq-page strong { font:680 52px/.99 Inter,system-ui,sans-serif; letter-spacing:-.058em; display:block; margin:17px 0 14px; color:#092640 }
    .pq-act .pq-graphic { display:flex; gap:7px; height:40px; align-items:end }
    .pq-act .pq-graphic i { width:17px; height:var(--h); background:#144cce; border-radius:2px }
    .pq-act .pq-graphic i:nth-child(even) {background:#6ea8f8}
    .pq-act .pq-slot {position:absolute; top:148px; right:40px; width:212px; height:190px; border:2px dashed #b6c9e6; border-radius:8px}
    .pq-act .pq-read {position:absolute; width:246px; top:362px; right:23px; color:#1448ac; font-size:22px; text-align:center; font-weight:600 }
    .pq-act .pq-head { height:83px; padding:0 26px; gap:15px; font-size:30px; border-bottom:1px solid #c9dce8; white-space:nowrap }
    .pq-act .pq-badge { background:#d8efed; color:#086c60; font-size:22px; border-radius:24px; margin-left:auto; padding:5px 16px; font-weight:600 }
    .pq-act .pq-meta { justify-content:space-between; font-size:21px; color:#49657b; margin:21px 28px 8px }
    .pq-act .pq-meta span:first-child { color:#0064ac; font-weight:620 }
    .pq-act .pq-record { margin:0 28px; font-size:32px; font-weight:640; letter-spacing:-.042em }
    .pq-act .pq-authors { margin:4px 28px 21px; font-size:25px; color:#314e69 }
    .pq-act .pq-formats { margin:0 28px; gap:8px; padding:4px; background:#deebf6; border-radius:14px }
    .pq-act .pq-format { font-size:22px; flex:auto; line-height:44px; text-align:center; color:#415b74; font-weight:540; border-radius:10px }
    .pq-act .pq-format.pq-picked { background:#fff; color:#05589b; box-shadow:0 1px 5px #0f395b22; font-weight:630 }
    .pq-act .pq-preview { padding:17px 28px; font-size:23px; color:#164d79; white-space:nowrap }
    .pq-act .pq-foot { position:absolute; height:69px; bottom:0; left:0; right:0; padding:0 26px; gap:12px; color:#32516d; font-size:22px; border-top:1px solid #c9dce8; white-space:nowrap }
    .pq-act .pq-foot > span:first-child {margin-right:auto; font-weight:550}
    .pq-act .pq-key {background:white; border:1px solid #aec5d9; border-bottom-width:2px; padding:3px 8px; border-radius:7px; line-height:1; font-weight:600 }
    .pq-act .pq-pressed {background:#0878e7; color:#fff; border-color:#0563bb; transform:translateY(2px)}
    .pq-act .pq-query + .pq-caret {margin-left:-11px}
    .pq-act .pq-address { font-size:23px; color:#103c67; letter-spacing:-.034em }
    .pq-act .pq-address:empty::after {content:"Paste a link"; font-size:28px; color:#647d92}
    .pq-act .pq-caret {height:29px; width:2px; background:#0687ff; margin-right:-12px}
    .pq-act .pq-code {position:absolute; left:257px; top:128px; display:block; width:246px; height:246px; border-radius:8px; box-shadow:0 2px 9px #0b31511a; transform-origin:center}
    .pq-act .pq-code.pq-onpage { box-shadow:none; border-radius:0 }
  `;
  const ease = (t, a, b) => {
    const x = Math.min(1, Math.max(0, (t - a) / (b - a)));
    return x * x * (3 - 2 * x);
  };
  window.createPaperQRAct = (host) => {
    host.innerHTML = `<style>${styles}</style><div class="pq-act" aria-hidden="true">
      <div class="pq-window pq-sheet">
        <div class="pq-bar"><i></i>Reading group</div>
        <div class="pq-mast">Journal Club <span>READING 04</span></div>
        <div class="pq-page">
          <div class="pq-graphic">${[20, 34, 13, 26, 40, 18, 28, 12].map((h) => '<i style="--h:' + h + 'px"></i>').join('')}</div>
          <strong>Graphical<br>Perception</strong>W. S. Cleveland<br>R. McGill &nbsp;·&nbsp; 1984
        </div>
        <div class="pq-slot"></div><div class="pq-read">Read the paper</div>
      </div>
      <div class="pq-window pq-paper">
        <div class="pq-head">${loupe}<span class="pq-query"></span><span class="pq-caret"></span><span class="pq-badge">Paper</span></div>
        <div class="pq-result">
          <div class="pq-meta"><span>Crossref</span><span>Journal article &nbsp;·&nbsp; 1984</span></div>
          <div class="pq-record">Graphical Perception</div>
          <div class="pq-authors">W. S. Cleveland &amp; R. McGill</div>
          <div class="pq-formats">${formats.map((label) => '<div class="pq-format">' + label + '</div>').join('')}</div>
          <div class="pq-preview"><span></span></div>
          <div class="pq-foot"><span>1 result</span><span class="pq-key">⇥</span>Format<span class="pq-key">↩</span>Copy and close</div>
        </div>
      </div>
      <div class="pq-window pq-qr">
        <div class="pq-head"><span class="pq-caret"></span><span class="pq-address"></span><span class="pq-badge">QR</span></div>
        <div class="pq-foot"><span>On this Mac</span><span class="pq-key">↩</span>Copy and close</div>
      </div>
      ${svg}
    </div>`;
    const el = (sel) => host.querySelector('.pq-' + sel);
    const paper = el('paper'),
      queryField = el('query'),
      preview = el('preview span'),
      result = el('result');
    const choices = [...host.querySelectorAll('.pq-format')],
      keys = [...host.querySelectorAll('.pq-key')];
    const qr = el('qr'),
      address = el('address'),
      cursor = el('qr .pq-caret'),
      foot = el('qr .pq-foot');
    const slot = el('slot'),
      code = el('code'),
      sheet = el('sheet');
    const set = (element, text) => {
      if (element.textContent !== text) element.textContent = text;
    };
    const pad = (element, open, progress) => {
      const h = 84 + 342 * open;
      element.style.height = h + 'px';
      element.style.opacity = progress;
      element.style.transform =
        'translateY(' + ((426 - h) / 2 + (1 - progress) * 14) + 'px) scale(' + (0.96 + 0.04 * progress) + ')';
    };
    function paint(t) {
      const loaded = ease(t, 1.26, 1.72),
        hide = ease(t, 5.63, 6.12);
      const format = t >= 4 ? 2 : t >= 3.25 ? 1 : 0;
      pad(paper, loaded, 1 - hide);
      set(queryField, query.slice(0, Math.floor(t * 18)));
      queryField.nextElementSibling.style.opacity = 1 - loaded;
      result.style.opacity = ease(t, 1.4, 1.76);
      choices.forEach((c, i) => c.classList.toggle('pq-picked', i === format));
      set(preview, format === 2 ? link : 'Cleveland, W. S., & McGill, R. (1984). Graphical Perception…');
      preview.style.background = t >= 5.16 ? '#b8dcff' : 'transparent';
      [
        Math.abs(t - 3.25) < 0.18 || Math.abs(t - 4) < 0.18,
        Math.abs(t - 5.22) < 0.2,
        Math.abs(t - 11.73) < 0.2,
      ].forEach((pressed, i) => keys[i].classList.toggle('pq-pressed', pressed));
      const summon = ease(t, 6.53, 6.97),
        open = ease(t, 7.99, 8.52),
        close = ease(t, 11.98, 12.41);
      pad(qr, open, summon - close);
      set(address, t >= 7.88 ? link : '');
      cursor.style.display = t >= 7.88 ? 'none' : 'block';
      address.style.background = t >= 7.88 && t < 8.57 ? '#bddeff' : 'transparent';
      foot.style.opacity = open;
      sheet.style.opacity = 1 - 0.55 * (1 - hide + summon - close);
      const reveal = ease(t, 8.33, 8.84),
        pasted = ease(t, 12.95, 13.32);
      slot.style.opacity = 1 - pasted;
      const onPage = t >= 12.76;
      code.classList.toggle('pq-onpage', onPage);
      code.style.opacity = onPage ? pasted : reveal - close;
      code.style.outline = t >= 11.68 && t < 12.36 ? '4px solid #1281ee' : 'none';
      code.style.transform = onPage
        ? 'translate(193px,25px) scale(' + (0.83 + 0.1 * pasted) + ')'
        : 'scale(' + (0.925 + 0.075 * reveal - 0.055 * close) + ')';
    }
    paint(0);
    return paint;
  };
})();
