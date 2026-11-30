// =============================================================================
// app.js — Lógica de la cuenta regresiva para Año Nuevo
// -----------------------------------------------------------------------------
// - Calcula el tiempo hasta el próximo 1 de enero 00:00:00 en la HORA LOCAL
//   del navegador. Al llegar a cero lanza confeti y pasa al año siguiente.
// - Modo demo para probar la celebración: ?demo=10 (faltan 10 segundos).
// =============================================================================
(() => {
  'use strict';

  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const $ = (sel) => document.querySelector(sel);

  // --- Reloj (con desfase opcional para el modo demo) -----------------------
  const nextNewYear = (d) => new Date(d.getFullYear() + 1, 0, 1, 0, 0, 0, 0);
  let offsetMs = 0;
  const demoSeconds = Number(new URLSearchParams(location.search).get('demo'));
  if (Number.isFinite(demoSeconds) && demoSeconds > 0) {
    const real = new Date();
    offsetMs = nextNewYear(real).getTime() - demoSeconds * 1000 - real.getTime();
  }
  const now = () => new Date(Date.now() + offsetMs);

  // --- Elementos ------------------------------------------------------------
  const units = {
    days: $('[data-unit="days"]'),
    hours: $('[data-unit="hours"]'),
    minutes: $('[data-unit="minutes"]'),
    seconds: $('[data-unit="seconds"]'),
  };
  const els = {
    clock: $('#clock'),
    celebrate: $('#celebrate'),
    celebrateSub: $('#celebrate-sub'),
    headline: $('#headline'),
    targetYear: $('#target-year'),
    targetDate: $('#target-date'),
    progressLabel: $('#progress-label'),
    bar: $('#bar'),
    barFill: $('#bar-fill'),
    tz: $('#tz'),
  };

  els.tz.textContent = Intl.DateTimeFormat().resolvedOptions().timeZone || 'local';

  // --- Dígitos animados -----------------------------------------------------
  // Cada unidad se compone de "ventanas" (.d). Si un dígito cambia, el valor
  // viejo sale hacia arriba y el nuevo entra desde abajo.
  function setDigits(container, text) {
    const current = container.dataset.value;
    if (current === text) return;

    // Si cambia la cantidad de dígitos (p. ej. 100 → 99 días), se reconstruye
    if (!current || current.length !== text.length) {
      container.replaceChildren(
        ...[...text].map((ch) => {
          const win = document.createElement('span');
          win.className = 'd';
          const s = document.createElement('span');
          s.textContent = ch;
          win.append(s);
          return win;
        })
      );
      container.dataset.value = text;
      return;
    }

    [...text].forEach((ch, i) => {
      if (ch === current[i]) return;
      const win = container.children[i];
      // Quitar restos de animaciones anteriores
      win.querySelectorAll('.out').forEach((n) => n.remove());
      const old = win.lastElementChild;
      if (old) {
        old.className = 'out';
        old.addEventListener('animationend', () => old.remove(), { once: true });
        if (reduceMotion) old.remove();
      }
      const next = document.createElement('span');
      next.className = 'in';
      next.textContent = ch;
      win.append(next);
    });
    container.dataset.value = text;
  }

  const pad = (n, len = 2) => String(n).padStart(len, '0');
  const fmtPct = new Intl.NumberFormat('es', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const fmtDate = new Intl.DateTimeFormat('es', { day: 'numeric', month: 'long', year: 'numeric' });

  // --- Render de cada segundo -----------------------------------------------
  let target = nextNewYear(now());
  let celebrating = false;

  function render() {
    const t = now();

    // ¿Cruzamos la medianoche del 1 de enero?
    if (t >= target) {
      celebrate(target.getFullYear());
      target = nextNewYear(t);
    }

    const remaining = Math.max(0, target - t);
    const totalSec = Math.floor(remaining / 1000);
    const days = Math.floor(totalSec / 86400);
    const hours = Math.floor((totalSec % 86400) / 3600);
    const minutes = Math.floor((totalSec % 3600) / 60);
    const seconds = totalSec % 60;

    setDigits(units.days, pad(days));
    setDigits(units.hours, pad(hours));
    setDigits(units.minutes, pad(minutes));
    setDigits(units.seconds, pad(seconds));

    const year = target.getFullYear();
    els.targetYear.textContent = String(year);
    els.targetDate.textContent = `${fmtDate.format(target)} · 00:00`;
    document.title = `${days}d ${pad(hours)}:${pad(minutes)}:${pad(seconds)} · Año Nuevo ${year}`;

    // Progreso del año en curso
    const yearStart = new Date(year - 1, 0, 1);
    const pct = Math.min(100, Math.max(0, ((t - yearStart) / (target - yearStart)) * 100));
    els.barFill.style.width = `${pct}%`;
    els.bar.setAttribute('aria-valuenow', pct.toFixed(1));
    els.progressLabel.textContent = `${fmtPct.format(pct)} % de ${year - 1} completado`;
  }

  // Se agenda justo al inicio de cada segundo para que el cambio sea preciso
  function tick() {
    render();
    const msToNextSecond = 1000 - (now().getTime() % 1000);
    setTimeout(tick, msToNextSecond + 5);
  }

  // --- Celebración ----------------------------------------------------------
  function celebrate(newYear) {
    if (celebrating) return;
    celebrating = true;
    els.celebrateSub.textContent = `Bienvenido ${newYear}. Ya empieza la cuenta para ${newYear + 1}.`;
    els.celebrate.hidden = false;
    els.headline.textContent = 'Próxima parada';
    launchConfetti();
    setTimeout(() => {
      els.celebrate.hidden = true;
      els.headline.textContent = 'Faltan para';
      celebrating = false;
    }, 20000);
  }

  // --- Canvas: cielo estrellado ---------------------------------------------
  function setupCanvas(canvas) {
    const ctx = canvas.getContext('2d');
    const resize = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.floor(innerWidth * dpr);
      canvas.height = Math.floor(innerHeight * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };
    resize();
    addEventListener('resize', resize);
    return ctx;
  }

  const skyCtx = setupCanvas($('#sky'));
  const stars = Array.from({ length: 140 }, () => ({
    x: Math.random(),
    y: Math.random(),
    r: Math.random() * 1.3 + 0.3,
    phase: Math.random() * Math.PI * 2,
    speed: Math.random() * 0.8 + 0.2,
  }));

  function drawSky(time = 0) {
    skyCtx.clearRect(0, 0, innerWidth, innerHeight);
    for (const s of stars) {
      const alpha = reduceMotion ? 0.7 : 0.35 + 0.65 * Math.abs(Math.sin(s.phase + (time / 1000) * s.speed));
      skyCtx.beginPath();
      skyCtx.arc(s.x * innerWidth, s.y * innerHeight, s.r, 0, Math.PI * 2);
      skyCtx.fillStyle = `rgba(255,255,255,${alpha.toFixed(3)})`;
      skyCtx.fill();
    }
    if (!reduceMotion) requestAnimationFrame(drawSky);
  }

  // --- Canvas: confeti ------------------------------------------------------
  const confettiCtx = setupCanvas($('#confetti'));
  const COLORS = ['#a78bfa', '#60a5fa', '#f472b6', '#fcd34d', '#34d399', '#ffffff'];

  function launchConfetti() {
    const count = reduceMotion ? 60 : 220;
    const pieces = Array.from({ length: count }, () => ({
      x: innerWidth / 2 + (Math.random() - 0.5) * innerWidth * 0.3,
      y: innerHeight * 0.35,
      vx: (Math.random() - 0.5) * 14,
      vy: Math.random() * -14 - 4,
      w: Math.random() * 8 + 5,
      h: Math.random() * 4 + 3,
      rot: Math.random() * Math.PI,
      vr: (Math.random() - 0.5) * 0.3,
      color: COLORS[Math.floor(Math.random() * COLORS.length)],
    }));
    const start = performance.now();
    const DURATION = 7000;

    function frame(time) {
      const elapsed = time - start;
      confettiCtx.clearRect(0, 0, innerWidth, innerHeight);
      for (const p of pieces) {
        p.vy += 0.28; // gravedad
        p.vx *= 0.99; // rozamiento
        p.x += p.vx;
        p.y += p.vy;
        p.rot += p.vr;
        confettiCtx.save();
        confettiCtx.globalAlpha = Math.max(0, 1 - elapsed / DURATION);
        confettiCtx.translate(p.x, p.y);
        confettiCtx.rotate(p.rot);
        confettiCtx.fillStyle = p.color;
        confettiCtx.fillRect(-p.w / 2, -p.h / 2, p.w, p.h);
        confettiCtx.restore();
      }
      if (elapsed < DURATION) requestAnimationFrame(frame);
      else confettiCtx.clearRect(0, 0, innerWidth, innerHeight);
    }
    requestAnimationFrame(frame);
  }

  // --- Inicio ---------------------------------------------------------------
  drawSky();
  tick();
})();
