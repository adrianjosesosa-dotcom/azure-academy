// Pruebas de la API con un repositorio de puntajes en memoria (sin PostgreSQL)
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');

const { createApp, clientIp } = require('../src/app');
const { createSessionStore } = require('../src/game/sessions');
const { normalizeName } = require('../src/routes/games');

const silentLogger = { error() {}, warn() {}, log() {} };

function fakeRepo() {
  const rows = [];
  return {
    available: true,
    rows,
    async getTop(level) {
      return rows
        .filter((r) => r.level === level)
        .sort((a, b) => b.score - a.score || a.createdAt - b.createdAt)
        .slice(0, 10);
    },
    async qualifies(level, score) {
      if (score <= 0) return false;
      const top = await this.getTop(level);
      return top.length < 10 || score > top[top.length - 1].score;
    },
    async insert(r) {
      rows.push({ ...r, createdAt: Date.now() + rows.length });
    },
    async ping() {},
  };
}

async function startServer(t, scoresRepo = fakeRepo()) {
  const sessions = createSessionStore();
  const app = createApp({ scoresRepo, sessions, logger: silentLogger });
  const server = await new Promise((resolve) => {
    const s = app.listen(0, '127.0.0.1', () => resolve(s));
  });
  t.after(() => {
    sessions.stop();
    server.close();
  });
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = async (path, body) => {
    const res = await fetch(base + path, {
      method: body === undefined ? 'GET' : 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let json = null;
    try { json = JSON.parse(text); } catch { /* no JSON */ }
    return { status: res.status, json, headers: res.headers, text };
  };
  return { call, sessions, scoresRepo };
}

/** Juega una partida completa conociendo el tablero (acceso directo al servidor). */
async function playPerfect(call, sessions, level = 'facil') {
  const created = await call('/api/games', { level });
  assert.equal(created.status, 201);
  const { gameId } = created.json;
  const board = sessions.get(gameId).board;
  const seen = new Set();
  let last;
  for (let i = 0; i < board.length; i++) {
    if (seen.has(i)) continue;
    const j = board.findIndex((s, k) => k !== i && s === board[i]);
    seen.add(i).add(j);
    await call(`/api/games/${gameId}/flip`, { index: i });
    last = await call(`/api/games/${gameId}/flip`, { index: j });
  }
  return { gameId, final: last.json };
}

test('healthz y cabeceras de seguridad', async (t) => {
  const { call } = await startServer(t);
  const h = await call('/healthz');
  assert.equal(h.status, 200);
  assert.deepEqual(h.json, { status: 'ok' });
  assert.match(h.headers.get('content-security-policy'), /default-src 'self'/);
  assert.match(h.headers.get('strict-transport-security'), /max-age=31536000/);
  assert.equal(h.headers.get('x-powered-by'), null);

  const deep = await call('/healthz?deep=1');
  assert.deepEqual(deep.json, { status: 'ok', db: 'ok' });
});

test('healthz?deep=1 devuelve 503 si la BD falla, sin detalles', async (t) => {
  const repo = fakeRepo();
  repo.ping = async () => { throw new Error('connect ECONNREFUSED 10.10.12.10:5432'); };
  const { call } = await startServer(t, repo);
  const deep = await call('/healthz?deep=1');
  assert.equal(deep.status, 503);
  assert.ok(!deep.text.includes('10.10.12.10'));
});

test('sirve la página principal', async (t) => {
  const { call } = await startServer(t);
  const page = await call('/');
  assert.equal(page.status, 200);
  assert.match(page.text, /Encuentra las/);
});

test('crear partida: valida el nivel', async (t) => {
  const { call } = await startServer(t);
  for (const [level, size, cards] of [['facil', 4, 16], ['intermedio', 6, 36], ['dificil', 8, 64]]) {
    const r = await call('/api/games', { level });
    assert.equal(r.status, 201);
    assert.equal(r.json.size, size);
    assert.equal(r.json.cards, cards);
  }
  assert.equal((await call('/api/games', { level: 'imposible' })).status, 400);
  assert.equal((await call('/api/games', {})).status, 400);
});

test('JSON inválido o demasiado grande → 400', async (t) => {
  const { call } = await startServer(t);
  const big = await call('/api/games', { level: 'x'.repeat(5000) });
  assert.equal(big.status, 400);
});

test('partida completa → entra al Top 10 → guarda el nombre una sola vez', async (t) => {
  const { call, sessions, scoresRepo } = await startServer(t);
  const { gameId, final } = await playPerfect(call, sessions, 'facil');

  assert.equal(final.finished, true);
  assert.equal(final.moves, 8);
  assert.equal(final.qualifies, true);
  assert.ok(final.score > 0);

  const bad = await call(`/api/games/${gameId}/score`, { name: '<script>alert(1)</script>' });
  assert.equal(bad.status, 400);
  assert.equal(bad.json.error, 'invalid_name');

  const ok = await call(`/api/games/${gameId}/score`, { name: '  José   Pérez ' });
  assert.equal(ok.status, 201);
  assert.equal(ok.json.top[0].name, 'José Pérez');
  assert.equal(scoresRepo.rows.length, 1);

  // La partida se elimina tras guardar: no se puede reenviar
  const again = await call(`/api/games/${gameId}/score`, { name: 'Otro' });
  assert.equal(again.status, 404);

  const lb = await call('/api/leaderboard?level=facil');
  assert.equal(lb.status, 200);
  assert.equal(lb.json.top.length, 1);
  assert.equal((await call('/api/leaderboard?level=intermedio')).json.top.length, 0);
});

test('no se puede guardar puntaje si la partida no terminó o no califica', async (t) => {
  const repo = fakeRepo();
  const { call, sessions } = await startServer(t, repo);

  const created = await call('/api/games', { level: 'facil' });
  const early = await call(`/api/games/${created.json.gameId}/score`, { name: 'Ana' });
  assert.equal(early.status, 409);

  // Top 10 lleno con puntajes imposibles de superar
  for (let i = 0; i < 10; i++) repo.rows.push({ level: 'facil', name: `P${i}`, score: 999_999, createdAt: i });
  const { gameId, final } = await playPerfect(call, sessions, 'facil');
  assert.equal(final.qualifies, false);
  const denied = await call(`/api/games/${gameId}/score`, { name: 'Ana' });
  assert.equal(denied.status, 403);
  assert.equal(denied.json.error, 'not_qualified');
});

test('sin BD el juego funciona pero no hay Top 10', async (t) => {
  const { call, sessions } = await startServer(t, { available: false });
  const { gameId, final } = await playPerfect(call, sessions, 'facil');
  assert.equal(final.finished, true);
  assert.equal(final.qualifies, false);
  assert.equal(final.leaderboard, false);
  assert.equal((await call('/api/leaderboard?level=facil')).status, 503);
  assert.equal((await call(`/api/games/${gameId}/score`, { name: 'Ana' })).status, 403);
  assert.deepEqual((await call('/healthz?deep=1')).json, { status: 'ok', db: 'not_configured' });
});

test('partida inexistente → 404 y ruta API desconocida → 404 JSON', async (t) => {
  const { call } = await startServer(t);
  assert.equal((await call('/api/games/no-existe/flip', { index: 0 })).status, 404);
  const unknown = await call('/api/nada');
  assert.equal(unknown.status, 404);
  assert.equal(unknown.json.error, 'not_found');
});

test('normalizeName', () => {
  assert.equal(normalizeName('  Ana   María '), 'Ana María');
  assert.equal(normalizeName('Ñandú_2.0-x'), 'Ñandú_2.0-x');
  assert.equal(normalizeName(''), null);
  assert.equal(normalizeName('   '), null);
  assert.equal(normalizeName('a'.repeat(21)), null);
  assert.equal(normalizeName('<b>'), null);
  assert.equal(normalizeName("Robert'); DROP TABLE scores;--"), null);
  assert.equal(normalizeName(42), null);
});

test('clientIp quita el puerto que agrega App Service', () => {
  assert.equal(clientIp({ ip: '203.0.113.5:51234', socket: {} }), '203.0.113.5');
  assert.equal(clientIp({ ip: '203.0.113.5', socket: {} }), '203.0.113.5');
  assert.equal(clientIp({ ip: '[2001:db8::1]:443', socket: {} }), '2001:db8::1');
  assert.equal(clientIp({ ip: '2001:db8::1', socket: {} }), '2001:db8::1');
});
