// =============================================================================
// server.js — Punto de entrada del juego de memoria
// -----------------------------------------------------------------------------
// - Escucha en process.env.PORT (App Service lo define, normalmente 8080).
// - HTTPS lo pone el front-end de App Service; aquí llega HTTP interno.
// - Al recibir SIGTERM (reinicio/escalado) cierra el servidor y el pool de la BD.
// =============================================================================
'use strict';

const { loadConfig } = require('./config');
const { createPool } = require('./db/pool');
const { createScoresRepo } = require('./db/scores.repo');
const { createSessionStore } = require('./game/sessions');
const { createApp } = require('./app');

const config = loadConfig();
const pool = createPool(config.db);
const scoresRepo = pool ? createScoresRepo(pool) : { available: false };
const sessions = createSessionStore();

if (!pool) console.warn('⚠️  PGHOST no definido: el juego funciona, pero sin Top 10.');

const app = createApp({ scoresRepo, sessions, isProduction: config.isProduction });

const server = app.listen(config.port, () => {
  console.log(`memory-game escuchando en el puerto ${config.port}`);
});

function shutdown(signal) {
  console.log(`${signal} recibido: cerrando...`);
  sessions.stop();
  server.close(async () => {
    if (pool) await pool.end().catch(() => {});
    process.exit(0);
  });
  // Si algo se queda colgado, salir igual
  setTimeout(() => process.exit(1), 10_000).unref();
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
