// =============================================================================
// game/engine.js — Lógica de una partida (el SERVIDOR es quien manda)
// -----------------------------------------------------------------------------
// - El tablero se baraja con crypto.randomInt (Fisher-Yates) y nunca se envía
//   completo al navegador: cada carta se revela solo cuando se voltea.
// - Movimientos, tiempo y puntaje se calculan aquí: el cliente no puede
//   enviar su propio puntaje.
// =============================================================================
'use strict';

const crypto = require('node:crypto');

// 32 símbolos distintos: suficiente para el nivel difícil (8×8 = 32 pares)
const SYMBOLS = Object.freeze([
  '🐶', '🐱', '🐭', '🐹', '🐰', '🦊', '🐻', '🐼',
  '🐨', '🐯', '🦁', '🐮', '🐷', '🐸', '🐵', '🐔',
  '🐧', '🐦', '🦆', '🦉', '🐺', '🐴', '🦄', '🐝',
  '🐛', '🦋', '🐌', '🐞', '🐢', '🐍', '🐙', '🦀',
]);

class GameError extends Error {
  constructor(code, message, status = 400) {
    super(message);
    this.code = code;
    this.status = status;
  }
}

/** Baraja una copia del arreglo con Fisher-Yates y aleatoriedad criptográfica. */
function shuffle(items) {
  const result = [...items];
  for (let i = result.length - 1; i > 0; i--) {
    const j = crypto.randomInt(i + 1);
    [result[i], result[j]] = [result[j], result[i]];
  }
  return result;
}

/** Crea el tablero: elige `pairs` símbolos al azar, los duplica y baraja. */
function createBoard(level) {
  if (level.pairs > SYMBOLS.length) {
    throw new Error(`El nivel ${level.id} necesita ${level.pairs} símbolos y solo hay ${SYMBOLS.length}`);
  }
  const chosen = shuffle(SYMBOLS).slice(0, level.pairs);
  return shuffle([...chosen, ...chosen]);
}

function computeScore(level, moves, seconds) {
  const misses = Math.max(0, moves - level.pairs);
  const raw = level.base - level.movePenalty * misses - level.secondPenalty * seconds;
  return Math.max(0, Math.round(raw));
}

class Game {
  /**
   * @param {object} level  nivel de levels.js
   * @param {object} [opts] { board, now } para pruebas
   */
  constructor(level, opts = {}) {
    this.id = crypto.randomUUID();
    this.level = level;
    this.board = opts.board ?? createBoard(level);
    this.matched = new Array(this.board.length).fill(false);
    this.firstPick = null;
    this.moves = 0;
    this.pairsFound = 0;
    this.createdAt = opts.now ?? Date.now();
    this.startedAt = null; // el cronómetro arranca con el primer volteo
    this.finishedAt = null;
    this.score = null;
    this.qualifies = false;
    this.scoreSubmitted = false;
  }

  get finished() {
    return this.finishedAt !== null;
  }

  get seconds() {
    if (this.startedAt === null) return 0;
    const end = this.finishedAt ?? Date.now();
    return Math.round((end - this.startedAt) / 1000);
  }

  /** Voltea una carta. Devuelve lo que el navegador necesita para pintarla. */
  flip(index, now = Date.now()) {
    if (this.finished) throw new GameError('game_finished', 'La partida ya terminó', 409);
    if (!Number.isInteger(index) || index < 0 || index >= this.board.length) {
      throw new GameError('invalid_index', 'Índice de carta inválido');
    }
    if (this.matched[index]) throw new GameError('already_matched', 'Esa carta ya está emparejada', 409);
    if (index === this.firstPick) throw new GameError('already_open', 'Esa carta ya está volteada', 409);

    if (this.startedAt === null) this.startedAt = now;
    const symbol = this.board[index];

    // Primera carta del intento
    if (this.firstPick === null) {
      this.firstPick = index;
      return { index, symbol, pending: true };
    }

    // Segunda carta: se cuenta un movimiento y se comprueba la pareja
    const previous = this.firstPick;
    this.firstPick = null;
    this.moves += 1;
    const match = this.board[previous] === symbol;
    if (match) {
      this.matched[previous] = true;
      this.matched[index] = true;
      this.pairsFound += 1;
    }

    const result = {
      index,
      symbol,
      pending: false,
      previous,
      match,
      moves: this.moves,
      pairsFound: this.pairsFound,
    };

    if (this.pairsFound === this.level.pairs) {
      this.finishedAt = now;
      this.score = computeScore(this.level, this.moves, this.seconds);
      Object.assign(result, { finished: true, score: this.score, seconds: this.seconds });
    }
    return result;
  }

  /** Estado público (sin revelar las cartas no emparejadas). */
  toPublic() {
    return {
      gameId: this.id,
      level: this.level.id,
      size: this.level.size,
      pairs: this.level.pairs,
      cards: this.board.length,
    };
  }
}

module.exports = { Game, GameError, SYMBOLS, createBoard, computeScore, shuffle };
