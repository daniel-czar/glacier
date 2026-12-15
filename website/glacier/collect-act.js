/* Three separate selections, one paste. All motion is a function of the playhead. */
(() => {
  const sources = [
    [
      'Safari',
      'Jazz in the park',
      '<circle cx="18" cy="18" r="16" fill="#148ef1"/><circle cx="18" cy="18" r="12" fill="none" stroke="#fff" stroke-dasharray="1 2"/><path fill="#fff" d="M8 28l7-13 6 6z"/><path fill="#ff5355" d="M28 8l-7 13-6-6z"/>',
    ],
    [
      'Calendar',
      'Saturday at 4 pm',
      '<rect x="2" y="2" width="32" height="32" rx="8" fill="#fff" stroke="#dae1e8"/><path fill="#ed504f" d="M2 12v-2a8 8 0 0 1 8-8h16a8 8 0 0 1 8 8v2z"/><path stroke="#273647" stroke-width="2.8" fill="none" stroke-linejoin="round" d="M12 17h12l-7 12"/>',
    ],
    [
      'Messages',
      'Meet by the bandstand',
      '<rect x="2" y="2" width="32" height="32" rx="8" fill="#2fc966"/><path fill="#fff" d="M18 8C4 8 3 21 11 25l-1 4 6-3C34 28 34 8 18 8z"/>',
    ],
  ];
  const notesIcon =
    '<rect x="2" y="2" width="32" height="32" rx="8" fill="#fff" stroke="#d8e0e9"/><path fill="#ffc632" d="M2 12v-2a8 8 0 0 1 8-8h16a8 8 0 0 1 8 8v2z"/><path stroke="#b2bdca" stroke-width="1.6" d="M7 17h22M7 22h22M7 27h22"/>';
  const stack =
    '<path d="M3 11 18 3l15 8-15 8zM3 18l15 8 15-8M3 25l15 8 15-8" fill="none" stroke="#0871c5" stroke-width="2.7" stroke-linecap="round" stroke-linejoin="round"/>';
  const icon = (path) =>
    '<svg width="36" height="36" viewBox="0 0 36 36" aria-hidden="true">' + path + '</svg>';
  const styles = `
    .gc-act { position:absolute; inset:0; color:#0a2945; font:500 28px/1.3 Inter,system-ui,sans-serif; letter-spacing:-.028em; text-align:left; pointer-events:none; user-select:none }
    .gc-act * { box-sizing:border-box }
    .gc-act .gc-window { position:absolute; border:1px solid #ffffffef; overflow:hidden; border-radius:24px;
      box-shadow:0 0 0 1px #043b6524,0 22px 50px -14px #072f5855,0 3px 8px #052d520d }
    .gc-act .gc-app { left:31px; top:19px; width:637px; height:211px; background:#fff }
    .gc-act .gc-bar { position:relative; height:65px; font-size:24px; color:#344963; font-weight:580; background:linear-gradient(#fff,#f4f6f9); border-bottom:1px solid #dfe6ed }
    .gc-act .gc-dots { position:absolute; top:24px; left:23px; width:16px; height:16px; border-radius:50%; background:#ff635c; box-shadow:26px 0 #ffbe34,52px 0 #28c841 }
    .gc-act .gc-name { position:absolute; inset:0; display:flex; gap:9px; align-items:center; justify-content:center }
    .gc-act .gc-line { position:absolute; left:35px; top:89px; line-height:42px; font-size:28px; transform-origin:0 50%; white-space:nowrap; padding:0 5px }
    .gc-act .gc-pad { top:170px; left:76px; width:654px; height:295px; border-radius:26px; background:linear-gradient(130deg,#fcfeffff,#edf7fffa 66%,#e5f1fdfa); box-shadow:0 0 0 1px #0e486329,0 27px 54px -12px #0225445e,0 5px 13px #03558e16 }
    .gc-act .gc-head { height:80px; display:flex; align-items:center; gap:12px; padding:0 26px; border-bottom:1px solid #cddfea; font-weight:600 }
    .gc-act .gc-count { font-size:23px; color:#506b82; font-weight:500; margin-left:6px; font-variant-numeric:tabular-nums }
    .gc-act .gc-paste { font-size:23px; font-weight:560; margin-left:auto; padding:7px 17px; border-radius:13px }
    .gc-act .gc-index { position:absolute; width:38px; height:38px; left:27px; border-radius:50%; font-weight:600; text-align:center; font-size:23px; line-height:38px; background:#d8eaff; color:#075ba0 }
    .gc-act .gc-rule { position:absolute; height:1px; background:#d7e4f0; width:562px; left:74px }
    .gc-act .gc-note { position:absolute; inset:0; font-size:34px; letter-spacing:-.045em; font-weight:660; padding:88px 39px }
    .gc-act .gc-caret { position:absolute; top:159px; left:40px; width:3px; height:37px; background:#ed9f00; border-radius:2px }
    .gc-act .gc-item:last-child::after { content:""; position:absolute; right:1px; top:4px; height:34px; width:3px; border-radius:2px; background:#e19804; opacity:var(--gc-cursor,0) }
    .gc-act .gc-item { position:absolute; white-space:nowrap; line-height:42px; left:0; top:0; padding:0 5px; transform-origin:0 50%; border-radius:5px }
  `;
  const ease = (t, a, b) => {
    const p = Math.max(0, Math.min(1, (t - a) / (b - a)));
    return p * p * (3 - 2 * p);
  };
  const mix = (a, b, f) => a + (b - a) * f;
  window.createCollectAct = (host) => {
    host.innerHTML = `<style>${styles}</style><div class="gc-act" aria-hidden="true">
      <div class="gc-window gc-app">
        <div class="gc-bar"><div class="gc-dots"></div>
          ${[...sources, ['Notes', '', notesIcon]].map(([name, , glyph]) => '<div class="gc-name">' + icon(glyph) + name + '</div>').join('')}
        </div>
        ${sources.map(([, text]) => '<div class="gc-line">' + text + '</div>').join('')}
        <div class="gc-note">Weekend plans<div class="gc-caret"></div></div>
      </div>
      <div class="gc-window gc-pad">
        <div class="gc-head">${icon(stack)}Collect<span class="gc-count"></span><span class="gc-paste">Paste All</span></div>
        ${sources.map((_, i) => '<div class="gc-index" style="top:' + (99 + 62 * i) + 'px">' + (i + 1) + '</div>' + (i < 2 ? '<div class="gc-rule" style="top:' + (149 + 62 * i) + 'px"></div>' : '')).join('')}
      </div>
      ${sources.map(([, text]) => '<div class="gc-item">' + text + '</div>').join('')}
    </div>`;
    const get = (c) => host.querySelector('.gc-' + c);
    const all = (c) => [...host.querySelectorAll('.gc-' + c)];
    const app = get('app'),
      pad = get('pad'),
      note = get('note'),
      caret = get('caret');
    const count = get('count'),
      paste = get('paste');
    const names = all('name'),
      lines = all('line'),
      items = all('item'),
      numbers = all('index');
    function paint(t) {
      // The top window becomes Notes. The whole selection travels together.
      const change = ease(t, 4.82, 5.24),
        put = ease(t, 5.44, 6.11);
      const flash = ease(t, 5.3, 5.48) - ease(t, 5.48, 5.8);
      const settle = ease(t, 6.12, 6.65);
      const total = [1.08, 2.58, 4.08].filter((end) => t >= end).length;
      app.style.transform = 'translate(' + change * 22 + 'px,' + put * 48 + 'px)';
      app.style.width = mix(637, 654, change) + 'px';
      app.style.height = mix(211, 356, change) + 'px';
      names[3].style.opacity = note.style.opacity = change;
      caret.style.opacity = t < 5.55 ? 1 : 0;
      items[2].style.setProperty('--gc-cursor', t >= 6.15 && (t < 6.74 || t >= 7.14) ? '1' : '0');
      pad.style.opacity = 1 - ease(t, 5.46, 5.88);
      pad.style.transform = 'translateY(' + put * 26 + 'px) scale(' + (1 - 0.045 * put) + ')';
      const label = total === 0 ? '' : total + ' collected';
      if (count.textContent !== label) count.textContent = label;
      paste.style.background = total === 3 ? '#0676e8' : '#dcebf8';
      paste.style.color = total === 3 ? 'white' : '#446a89';
      paste.style.transform = 'scale(' + (1 - flash * 0.07) + ')';
      items.forEach((item, i) => {
        const local = t - 1.5 * i,
          select = ease(local, 0.05, 0.53);
        const show =
          (i === 0 ? 1 : ease(local, -0.11, 0.12)) * (1 - (i === 2 ? change : ease(local, 1.28, 1.48)));
        const fly = ease(local, 0.63, 1.16);
        const join = ease(local, 1.06, 1.3);
        const line = lines[i];
        names[i].style.opacity = line.style.opacity = show;
        line.style.transform = 'translateY(' + (1 - show) * 6 + 'px) scale(1.1)';
        line.style.background =
          'linear-gradient(to right,#b5d9ff ' + select * 100 + '%,transparent ' + select * 100 + '%)';
        numbers[i].style.opacity = 0.27 + 0.73 * join;
        numbers[i].style.transform = 'scale(' + (1 + 0.12 * Math.sin(Math.PI * join)) + ')';
        // At pickup the travelling copy sits exactly on top of its source.
        const x = mix(mix(67, 153, fly), 89, put);
        const y = mix(mix(109, 268 + 62 * i, fly), 222 + 45 * i, put);
        const scale = mix(mix(1.1, 1, fly), 1.04, put);
        item.style.transform = 'translate(' + x + 'px,' + y + 'px) scale(' + scale + ')';
        item.style.opacity = local >= 0.63 ? 1 : 0;
        item.style.background = 'rgba(186,221,255,' + (1 - join + put * (1 - settle)) + ')';
        item.style.boxShadow = '0 6px 16px rgba(0,62,122,' + 0.17 * Math.sin(Math.PI * fly) + ')';
      });
    }
    paint(0);
    return paint;
  };
})();
