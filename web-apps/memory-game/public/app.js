// =============================================================================
// app.js — Interfaz del juego de memoria
// -----------------------------------------------------------------------------
// El navegador NO conoce el tablero: cada carta se pide al servidor al voltearla
// (POST /api/games/:id/flip). El servidor cuenta movimientos y tiempo y calcula
// el puntaje. Aquí solo se pinta el estado y se muestra un cronómetro local.
// Los datos del Top 10 se insertan siempre con textContent (nunca innerHTML).
// =============================================================================
'use strict';

(() => {
  const LEVELS = {
    facil: { label: 'Fácil', size: 4, pairs: 8 },
    intermedio: { label: 'Intermedio', size: 6, pairs: 18 },
    dificil: { label: 'Difícil', size: 8, pairs: 32 },
  };
  const MISMATCH_DELAY_MS = 850;
  const NAME_PATTERN = /^[\p{L}\p{N} _.-]{1,20}$/u;
  const NAME_KEY = 'memory-game:last-name';

  // --- Elementos -----------------------------------------------------------
  const $ = (id) => document.getElementById(id);
  const board = $('board');
  const statusEl = $('status');
  const statMoves = $('stat-moves');
  const statTime = $('stat-time');
  const statPairs = $('stat-pairs');
  const levelButtons = [...document.querySelectorAll('.level-btn')];
  const lbTabs = [...document.querySelectorAll('.lb-tab')];
  const lbList = $('lb-list');
  const lbEmpty = $('lb-empty');
  const dialog = $('end-dialog');
  const nameForm = $('name-form');
  const nameInput = $('player-name');
  const nameError = $('name-error');
  const saveButton = $('save-score');

  // --- Estado --------------------------------------------------------------
  const state = {
    level: 'facil',
    gameId: null,
    cards: [],
    open: null, // índice de la primera carta del intento
    busy: false, // esperando al servidor o mostrando un fallo
    moves: 0,
    pairs: 0,
    startedAt: null,
    timer: null,
    lbLevel: 'facil',
    lastSaved: null,
  };

  // --- Utilidades ----------------------------------------------------------
  async function api(path, options = {}) {
    const res = await fetch(path, {
      ...options,
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    });
    let body = {};
    try {
      body = await res.json();
    } catch {
      /* respuesta sin JSON */
    }
    if (!res.ok) {
      const err = new Error(body.message || `Error ${res.status}`);
      err.code = body.error;
      err.status = res.status;
      throw err;
    }
    return body;
  }

  const formatTime = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  const formatScore = (n) => n.toLocaleString('es');
  const setStatus = (text) => { statusEl.textContent = text; };
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  function updateStats() {
    statMoves.textContent = String(state.moves);
    statPairs.textContent = `${state.pairs}/${LEVELS[state.level].pairs}`;
  }

  function startTimer() {
    state.startedAt = Date.now();
    stopTimer();
    state.timer = setInterval(() => {
      statTime.textContent = formatTime(Math.floor((Date.now() - state.startedAt) / 1000));
    }, 250);
  }
  function stopTimer() {
    if (state.timer) clearInterval(state.timer);
    state.timer = null;
  }

  // --- Niveles -------------------------------------------------------------
  function selectLevel(level) {
    state.level = level;
    for (const b of levelButtons) b.setAttribute('aria-pressed', String(b.dataset.level === level));
    selectLeaderboard(level);
  }

  levelButtons.forEach((b) => b.addEventListener('click', () => {
    selectLevel(b.dataset.level);
    newGame();
  }));

  // --- Tablero -------------------------------------------------------------
  function renderBoard(total, size) {
    board.replaceChildren();
    board.style.setProperty('--size', String(size));
    state.cards = [];
    for (let i = 0; i < total; i++) {
      const card = document.createElement('button');
      card.type = 'button';
      card.className = 'card';
      card.dataset.index = String(i);
      card.setAttribute('aria-label', `Carta ${i + 1}, boca abajo`);
      const back = document.createElement('span');
      back.className = 'face back';
      const front = document.createElement('span');
      front.className = 'face front';
      front.setAttribute('aria-hidden', 'true');
      card.append(back, front);
      board.append(card);
      state.cards.push(card);
    }
  }

  function showCard(index, symbol) {
    const card = state.cards[index];
    card.querySelector('.front').textContent = symbol;
    card.classList.add('is-flipped');
    card.setAttribute('aria-label', `Carta ${index + 1}: ${symbol}`);
  }

  function hideCard(index) {
    const card = state.cards[index];
    card.classList.remove('is-flipped', 'is-miss');
    card.setAttribute('aria-label', `Carta ${index + 1}, boca abajo`);
    // Se borra el símbolo después de la animación para que no se pueda leer
    setTimeout(() => {
      if (!card.classList.contains('is-flipped')) card.querySelector('.front').textContent = '';
    }, 450);
  }

  function markMatched(a, b) {
    for (const i of [a, b]) {
      const card = state.cards[i];
      card.classList.add('is-matched');
      card.disabled = true;
    }
  }

  async function newGame() {
    stopTimer();
    state.busy = true;
    state.open = null;
    state.moves = 0;
    state.pairs = 0;
    state.startedAt = null;
    statTime.textContent = '0:00';
    updateStats();
    setStatus('Preparando el tablero…');
    try {
      const game = await api('/api/games', { method: 'POST', body: JSON.stringify({ level: state.level }) });
      state.gameId = game.gameId;
      renderBoard(game.cards, game.size);
      setStatus(`Nivel ${LEVELS[state.level].label}: encuentra las ${game.pairs} parejas.`);
    } catch (err) {
      setStatus(`No se pudo crear la partida: ${err.message}`);
    } finally {
      state.busy = false;
    }
  }

  board.addEventListener('click', async (event) => {
    const card = event.target.closest('.card');
    if (!card || state.busy || !state.gameId) return;
    const index = Number(card.dataset.index);
    if (card.classList.contains('is-matched') || index === state.open) return;

    state.busy = true;
    try {
      const r = await api(`/api/games/${encodeURIComponent(state.gameId)}/flip`, {
        method: 'POST',
        body: JSON.stringify({ index }),
      });
      if (state.startedAt === null) startTimer();
      showCard(r.index, r.symbol);

      if (r.pending) {
        state.open = r.index;
        return;
      }

      state.open = null;
      state.moves = r.moves;
      state.pairs = r.pairsFound;
      updateStats();

      if (r.match) {
        markMatched(r.previous, r.index);
      } else {
        state.cards[r.previous].classList.add('is-miss');
        state.cards[r.index].classList.add('is-miss');
        await sleep(MISMATCH_DELAY_MS);
        hideCard(r.previous);
        hideCard(r.index);
      }

      if (r.finished) finishGame(r);
    } catch (err) {
      if (err.code === 'game_not_found') {
        setStatus('La partida caducó. Empieza una nueva.');
        state.gameId = null;
      } else {
        setStatus(err.message);
      }
    } finally {
      state.busy = false;
    }
  });

  // --- Fin de partida ------------------------------------------------------
  function finishGame(r) {
    stopTimer();
    statTime.textContent = formatTime(r.seconds);
    setStatus('¡Completado!');
    $('end-score').textContent = formatScore(r.score);
    $('end-moves').textContent = String(r.moves);
    $('end-time').textContent = formatTime(r.seconds);

    const message = $('end-message');
    nameError.textContent = '';
    if (r.qualifies) {
      message.textContent = `🏆 ¡Entraste al Top 10 del nivel ${LEVELS[state.level].label}!`;
      nameForm.hidden = false;
      saveButton.disabled = false;
      nameInput.value = localStorage.getItem(NAME_KEY) || '';
    } else {
      message.textContent = r.leaderboard === false
        ? 'El Top 10 no está disponible en este momento.'
        : 'Esta vez no alcanzó para el Top 10. ¡Inténtalo de nuevo!';
      nameForm.hidden = true;
    }
    dialog.showModal();
    if (r.qualifies) nameInput.focus();
  }

  nameForm.addEventListener('submit', async (event) => {
    event.preventDefault();
    const name = nameInput.value.normalize('NFC').trim().replace(/\s+/g, ' ');
    if (!NAME_PATTERN.test(name)) {
      nameError.textContent = 'Usa de 1 a 20 letras, números, espacios, punto, guion o guion bajo.';
      return;
    }
    saveButton.disabled = true;
    nameError.textContent = '';
    try {
      const res = await api(`/api/games/${encodeURIComponent(state.gameId)}/score`, {
        method: 'POST',
        body: JSON.stringify({ name }),
      });
      localStorage.setItem(NAME_KEY, name);
      state.lastSaved = { level: res.level, name };
      nameForm.hidden = true;
      $('end-message').textContent = '✅ ¡Guardado! Mira tu posición en el Top 10.';
      selectLeaderboard(res.level, res.top);
    } catch (err) {
      nameError.textContent = err.message;
      if (err.code !== 'invalid_name' && err.code !== 'rate_limited') nameForm.hidden = true;
      else saveButton.disabled = false;
    }
  });

  $('close-dialog').addEventListener('click', () => dialog.close());
  $('play-again').addEventListener('click', () => {
    dialog.close();
    newGame();
  });
  $('new-game').addEventListener('click', newGame);

  // --- Top 10 --------------------------------------------------------------
  function renderLeaderboard(top) {
    lbList.replaceChildren();
    lbEmpty.hidden = top.length > 0;
    if (top.length === 0) lbEmpty.textContent = 'Aún no hay puntajes en este nivel. ¡Sé el primero!';
    for (const row of top) {
      const li = document.createElement('li');
      const name = document.createElement('span');
      name.className = 'lb-name';
      name.textContent = row.name;
      const meta = document.createElement('span');
      meta.className = 'lb-meta';
      meta.textContent = `${row.moves} movimientos · ${formatTime(row.seconds)}`;
      name.append(meta);
      const score = document.createElement('span');
      score.className = 'lb-score';
      score.textContent = formatScore(row.score);
      if (state.lastSaved && state.lastSaved.level === state.lbLevel && state.lastSaved.name === row.name) {
        li.classList.add('is-mine');
      }
      li.append(name, score);
      lbList.append(li);
    }
  }

  async function selectLeaderboard(level, preloaded) {
    state.lbLevel = level;
    for (const t of lbTabs) t.setAttribute('aria-selected', String(t.dataset.level === level));
    if (preloaded) return renderLeaderboard(preloaded);
    try {
      const res = await api(`/api/leaderboard?level=${encodeURIComponent(level)}`);
      if (state.lbLevel === level) renderLeaderboard(res.top);
    } catch (err) {
      lbList.replaceChildren();
      lbEmpty.hidden = false;
      lbEmpty.textContent = err.status === 503
        ? 'El Top 10 no está disponible en este momento.'
        : `No se pudo cargar el Top 10: ${err.message}`;
    }
  }

  lbTabs.forEach((t) => t.addEventListener('click', () => selectLeaderboard(t.dataset.level)));

  // --- Inicio --------------------------------------------------------------
  selectLevel('facil');
  newGame();
})();
