// Pruebas del motor del juego (node:test, sin dependencias extra)
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { Game, GameError, SYMBOLS, createBoard, computeScore } = require('../src/game/engine');
const { LEVELS, getLevel, publicLevels } = require('../src/game/levels');

test('los niveles tienen el tamaño y los pares correctos', () => {
  assert.deepEqual(
    publicLevels().map((l) => [l.id, l.size, l.pairs]),
    [['facil', 4, 8], ['intermedio', 6, 18], ['dificil', 8, 32]],
  );
  for (const level of Object.values(LEVELS)) {
    assert.equal(level.size * level.size, level.pairs * 2, `${level.id}: tablero completo`);
  }
});

test('getLevel solo acepta niveles de la lista blanca', () => {
  assert.equal(getLevel('facil').size, 4);
  assert.equal(getLevel('FACIL'), null);
  assert.equal(getLevel('__proto__'), null);
  assert.equal(getLevel('constructor'), null);
  assert.equal(getLevel(undefined), null);
  assert.equal(getLevel({}), null);
});

test('hay símbolos suficientes para el nivel difícil', () => {
  assert.equal(new Set(SYMBOLS).size, SYMBOLS.length);
  assert.ok(SYMBOLS.length >= LEVELS.dificil.pairs);
});

test('createBoard genera exactamente 2 cartas por símbolo', () => {
  for (const level of Object.values(LEVELS)) {
    const board = createBoard(level);
    assert.equal(board.length, level.pairs * 2);
    const counts = new Map();
    for (const s of board) counts.set(s, (counts.get(s) || 0) + 1);
    assert.equal(counts.size, level.pairs);
    for (const c of counts.values()) assert.equal(c, 2);
  }
});

test('computeScore: partida perfecta, penalizaciones y mínimo 0', () => {
  const facil = LEVELS.facil;
  assert.equal(computeScore(facil, 8, 0), 10_000);
  assert.equal(computeScore(facil, 10, 20), 10_000 - 150 * 2 - 10 * 20);
  assert.equal(computeScore(facil, 500, 5000), 0);
});

// Tablero fijo para pruebas: A A B B C C ... (8 pares)
function fixedBoard(pairs) {
  return SYMBOLS.slice(0, pairs).flatMap((s) => [s, s]);
}

test('flip: pareja, fallo, errores y fin de partida con puntaje', () => {
  const level = LEVELS.facil;
  const game = new Game(level, { board: fixedBoard(level.pairs) });
  let t = 1_000_000;

  // Fallo: carta 0 (A) con carta 2 (B)
  assert.deepEqual(game.flip(0, t), { index: 0, symbol: SYMBOLS[0], pending: true });
  assert.throws(() => game.flip(0, t), (e) => e instanceof GameError && e.code === 'already_open');
  const miss = game.flip(2, t);
  assert.equal(miss.match, false);
  assert.equal(miss.previous, 0);
  assert.equal(game.moves, 1);

  // Aciertos en orden
  for (let p = 0; p < level.pairs; p++) {
    t += 1000;
    game.flip(p * 2, t);
    const r = game.flip(p * 2 + 1, t);
    assert.equal(r.match, true);
    if (p < level.pairs - 1) assert.equal(r.finished, undefined);
    else {
      assert.equal(r.finished, true);
      assert.equal(r.moves, 9); // 1 fallo + 8 aciertos
      assert.equal(r.seconds, 8);
      assert.equal(r.score, computeScore(level, 9, 8));
    }
  }

  assert.throws(() => game.flip(0, t), (e) => e.code === 'game_finished');
});

test('flip rechaza índices inválidos y cartas ya emparejadas', () => {
  const level = LEVELS.facil;
  const game = new Game(level, { board: fixedBoard(level.pairs) });
  for (const bad of [-1, 16, 1.5, '0', null, undefined]) {
    assert.throws(() => game.flip(bad), (e) => e.code === 'invalid_index');
  }
  game.flip(0);
  game.flip(1);
  assert.throws(() => game.flip(0), (e) => e.code === 'already_matched');
});

test('toPublic no revela el tablero', () => {
  const game = new Game(LEVELS.dificil);
  const pub = game.toPublic();
  assert.deepEqual(Object.keys(pub).sort(), ['cards', 'gameId', 'level', 'pairs', 'size']);
  assert.equal(pub.cards, 64);
  assert.ok(!JSON.stringify(pub).includes(game.board[0]));
});
