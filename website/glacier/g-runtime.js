'use strict';
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
const $id = (id) => document.getElementById(id);
function glyph(id) {
  return '<svg class="icon" aria-hidden="true"><use href="#' + id + '"/></svg>';
}
function fitScene(wrapper, w, h) {
  wrapper.style.aspectRatio = w + ' / ' + h;
  const sync = () => {
    const child = wrapper.firstElementChild;
    if (child) child.style.transform = 'scale(' + wrapper.clientWidth / w + ')';
  };
  sync();
  new ResizeObserver(sync).observe(wrapper);
}
function makePlayer(root, duration, paint, options = {}) {
  const box = root.querySelector('.transport');
  const button = document.createElement('button');
  const slider = document.createElement('input');
  let title = box.dataset.title || 'Spotlight';
  let active = false,
    pos = 0,
    seen = false,
    pending = false,
    visible = false,
    atPoster = true;
  let frame = 0,
    origin = 0,
    timer = 0,
    lastPaint = -1,
    disposed = false;
  const clamp = (x) => Math.max(0, Math.min(x, duration));
  slider.type = 'range';
  slider.min = 0;
  slider.max = duration;
  slider.step = 0.05;
  slider.setAttribute('aria-label', title + ' timeline');
  box.prepend(button, slider);
  function put(t) {
    pos = clamp(t);
    paint(pos);
    slider.value = pos;
    slider.setAttribute('aria-valuetext', pos.toFixed(1) + ' of ' + duration + ' seconds');
    slider.style.setProperty('--pct', (100 * pos) / duration + '%');
  }
  function status() {
    const mode = active ? 'pause' : pos >= duration ? 'replay' : 'play';
    button.setAttribute('aria-label', mode[0].toUpperCase() + mode.slice(1) + ' ' + title + ' animation');
    button.innerHTML = glyph(mode);
  }
  function stop(resume = false) {
    clearTimeout(timer);
    cancelAnimationFrame(frame);
    pending = resume;
    active = false;
    status();
  }
  function tick(now) {
    if (!active || disposed) return;
    const t = (now - origin) / 1000;
    if (t >= duration) {
      put(duration);
      stop();
      if (options.returnPoster && !reduceMotion.matches) {
        timer = setTimeout(() => {
          if (disposed || active || pos < duration) return;
          const el = root.querySelector('.scene');
          const animation = el.animate([{ opacity: 1 }, { opacity: 0.05 }, { opacity: 1 }], {
            duration: 420,
            easing: 'ease-in-out',
          });
          timer = setTimeout(() => {
            if (!active && pos === duration) {
              paint(options.poster);
              atPoster = true;
            }
          }, 205);
          animation.onfinish = () => animation.cancel();
        }, 1600);
      }
      return;
    }
    if (now - lastPaint >= 24) {
      put(t);
      lastPaint = now;
    }
    frame = requestAnimationFrame(tick);
  }
  function start(hold = 0) {
    stop();
    seen = true;
    active = true;
    status();
    if (pos >= duration) pos = 0;
    const go = () => {
      if (disposed || !active) return;
      atPoster = false;
      origin = performance.now() - 1000 * pos;
      lastPaint = -1;
      frame = requestAnimationFrame(tick);
    };
    if (hold) timer = setTimeout(go, hold);
    else go();
  }
  button.addEventListener('click', () => (active ? stop() : start()));
  slider.addEventListener('input', () => {
    const running = active;
    stop();
    seen = true;
    atPoster = false;
    put(Number(slider.value));
    status();
    if (running && pos < duration) start();
  });
  const visibility = () => {
    if (!visible || document.hidden) {
      if (active) stop(true);
      return;
    }
    if (pending) start();
    else if (!seen && options.auto && !reduceMotion.matches) start(options.hold || 0);
  };
  const motion = () => {
    if (reduceMotion.matches) {
      stop();
      put(0);
      paint(options.poster);
      atPoster = true;
    }
  };
  const threshold = options.threshold ?? 0.24;
  const io = new IntersectionObserver(
    ([entry]) => {
      visible = entry.isIntersecting && entry.intersectionRatio >= threshold;
      visibility();
    },
    { threshold: [0, threshold] },
  );
  put(0);
  paint(reduceMotion.matches ? options.poster : (options.opening ?? options.poster));
  status();
  io.observe(root);
  document.addEventListener('visibilitychange', visibility);
  reduceMotion.addEventListener('change', motion);
  return {
    stop,
    start,
    replay() {
      pos = 0;
      start();
    },
    dispose() {
      disposed = true;
      stop();
      io.disconnect();
      document.removeEventListener('visibilitychange', visibility);
      reduceMotion.removeEventListener('change', motion);
      button.remove();
      slider.remove();
    },
  };
}
(() => {
  if ($id('watch')) {
    const film = $id('glacier-film');
    $id('watch').addEventListener('click', (e) => {
      e.preventDefault();
      window.mapPlayer?.stop();
      (film.querySelector('.gf-player') || film).scrollIntoView({
        block: 'center',
        behavior: reduceMotion.matches ? 'instant' : 'smooth',
      });
      const play = () => film.dispatchEvent(new CustomEvent('glacier:play'));
      if (reduceMotion.matches) play();
      else {
        let started = false;
        const go = () => {
          if (started) return;
          started = true;
          document.removeEventListener('scrollend', go);
          play();
        };
        document.addEventListener('scrollend', go, { once: true });
        setTimeout(go, 900);
      }
    });
  }
  if (!$id('pauseAI')) return;
  const ai = $id('pauseAI'),
    off = $id('offline');
  function redraw() {
    const paused = ai.getAttribute('aria-checked') === 'true';
    const offline = off.getAttribute('aria-checked') === 'true';
    const rows = [
      ['On this Mac', 'Ratio, QR, local file search', 'Available'],
      ['Online services', 'Paper lookup and Weather', offline ? 'Offline' : 'Available'],
      ['Local AI', 'Configured Ollama model', paused ? 'Paused' : 'Available'],
      ['Cloud AI', 'Configured cloud model', paused ? 'Paused' : offline ? 'Offline' : 'Available'],
    ];
    $id('available').innerHTML = rows
      .map(
        ([t, h, state]) =>
          '<div class="availability"><div>' +
          t +
          '<small>' +
          h +
          '</small></div><b class="' +
          (state === 'Available' ? '' : 'off') +
          '">' +
          state +
          '</b></div>',
      )
      .join('');
    $id('explainer').textContent = offline
      ? paused
        ? 'Only local tools and saved material are available. You can still look up papers you’ve copied before.'
        : 'Remote services are off. A configured model running on this Mac still works.'
      : paused
        ? 'Both local and cloud AI are paused. Registry searches and weather lookups can still go online.'
        : 'Automatic AI requests start off. You decide when to ask your chosen model for a result.';
  }
  [ai, off].forEach(
    (b) =>
      (b.onclick = () => {
        b.setAttribute('aria-checked', b.getAttribute('aria-checked') !== 'true');
        redraw();
      }),
  );
  redraw();
})();
