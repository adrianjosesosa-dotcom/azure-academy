// =============================================================================
// game/levels.js — Niveles de dificultad y reglas de puntaje
// -----------------------------------------------------------------------------
// score = max(0, base − movePenalty·(movimientos − pares) − secondPenalty·segundos)
//   - movimientos − pares = intentos fallidos (una partida perfecta tiene 0)
//   - los segundos se cuentan en el SERVIDOR desde el primer volteo
// Ajusta aquí los valores si quieres otro balance entre niveles.
// =============================================================================
'use strict';

const LEVELS = Object.freeze({
  facil: Object.freeze({
    id: 'facil',
    label: 'Fácil',
    size: 4, // 4×4
    pairs: 8,
    base: 10_000,
    movePenalty: 150,
    secondPenalty: 10,
    ttlMinutes: 30,
  }),
  intermedio: Object.freeze({
    id: 'intermedio',
    label: 'Intermedio',
    size: 6, // 6×6
    pairs: 18,
    base: 25_000,
    movePenalty: 120,
    secondPenalty: 8,
    ttlMinutes: 30,
  }),
  dificil: Object.freeze({
    id: 'dificil',
    label: 'Difícil',
    size: 8, // 8×8
    pairs: 32,
    base: 50_000,
    movePenalty: 100,
    secondPenalty: 6,
    ttlMinutes: 60,
  }),
});

/** Devuelve el nivel o null si no existe (lista blanca: nunca se usa el texto recibido tal cual). */
function getLevel(id) {
  return typeof id === 'string' && Object.hasOwn(LEVELS, id) ? LEVELS[id] : null;
}

/** Datos públicos de los niveles (para la interfaz). */
function publicLevels() {
  return Object.values(LEVELS).map(({ id, label, size, pairs }) => ({ id, label, size, pairs }));
}

module.exports = { LEVELS, getLevel, publicLevels };
