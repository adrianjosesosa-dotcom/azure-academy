// =============================================================================
// db/scores.repo.js — Acceso a la tabla "scores"
// -----------------------------------------------------------------------------
// Solo consultas parametrizadas ($1, $2...): nunca se concatena texto del usuario.
// El rol memory_app solo tiene SELECT e INSERT: no puede borrar ni modificar.
// =============================================================================
'use strict';

const TOP_SIZE = 10;

function createScoresRepo(pool) {
  return {
    available: Boolean(pool),

    /** Top 10 de un nivel: mayor puntaje primero; en empate gana el más antiguo. */
    async getTop(level) {
      const { rows } = await pool.query(
        `SELECT player_name AS name, score, moves, duration_s AS seconds, created_at AS "createdAt"
           FROM scores
          WHERE level = $1
          ORDER BY score DESC, created_at ASC
          LIMIT $2`,
        [level, TOP_SIZE],
      );
      return rows;
    },

    /** true si el puntaje entra en el Top 10 actual del nivel. */
    async qualifies(level, score) {
      if (score <= 0) return false;
      const top = await this.getTop(level);
      return top.length < TOP_SIZE || score > top[top.length - 1].score;
    },

    async insert({ level, name, score, moves, seconds }) {
      await pool.query(
        `INSERT INTO scores (level, player_name, score, moves, duration_s)
         VALUES ($1, $2, $3, $4, $5)`,
        [level, name, score, moves, seconds],
      );
    },

    /** Comprueba que la BD responde (para /healthz?deep=1). */
    async ping() {
      await pool.query('SELECT 1');
    },
  };
}

module.exports = { createScoresRepo, TOP_SIZE };
