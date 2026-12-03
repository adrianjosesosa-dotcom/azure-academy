// =============================================================================
// game/sessions.js — Partidas en curso, guardadas en memoria con caducidad
// -----------------------------------------------------------------------------
// - Cada partida caduca según el nivel (levels.js → ttlMinutes).
// - Hay un máximo de partidas simultáneas para evitar llenar la memoria.
// - ⚠️ Vale para UNA instancia (App Service Plan con capacity 1). Si se escala a
//   varias instancias, habría que guardar las partidas en PostgreSQL o Redis.
// =============================================================================
'use strict';

const { Game, GameError } = require('./engine');

function createSessionStore({ maxGames = 5000, sweepIntervalMs = 60_000, now = () => Date.now() } = {}) {
  const games = new Map(); // id → { game, expiresAt }

  function sweep() {
    const t = now();
    for (const [id, entry] of games) {
      if (entry.expiresAt <= t) games.delete(id);
    }
  }

  const timer = setInterval(sweep, sweepIntervalMs);
  timer.unref(); // no impide que el proceso termine

  return {
    create(level) {
      if (games.size >= maxGames) sweep();
      if (games.size >= maxGames) {
        throw new GameError('too_many_games', 'Servidor ocupado, inténtalo en un momento', 503);
      }
      const game = new Game(level, { now: now() });
      games.set(game.id, { game, expiresAt: now() + level.ttlMinutes * 60_000 });
      return game;
    },

    get(id) {
      const entry = typeof id === 'string' ? games.get(id) : undefined;
      if (!entry) return null;
      if (entry.expiresAt <= now()) {
        games.delete(id);
        return null;
      }
      return entry.game;
    },

    delete(id) {
      games.delete(id);
    },

    get size() {
      return games.size;
    },

    stop() {
      clearInterval(timer);
    },
  };
}

module.exports = { createSessionStore };
