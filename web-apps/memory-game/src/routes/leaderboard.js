// =============================================================================
// routes/leaderboard.js — Top 10 por nivel
//   GET /api/leaderboard?level=facil|intermedio|dificil
// =============================================================================
'use strict';

const express = require('express');
const { getLevel } = require('../game/levels');
const { GameError } = require('../game/engine');

function leaderboardRouter({ scoresRepo, logger }) {
  const router = express.Router();

  router.get('/', async (req, res) => {
    const level = getLevel(req.query.level);
    if (!level) throw new GameError('invalid_level', 'Nivel inválido: usa facil, intermedio o dificil');
    if (!scoresRepo.available) {
      throw new GameError('leaderboard_unavailable', 'El Top 10 no está configurado', 503);
    }
    try {
      res.json({ level: level.id, top: await scoresRepo.getTop(level.id) });
    } catch (err) {
      logger.error('No se pudo leer el Top 10:', err.message);
      throw new GameError('leaderboard_unavailable', 'El Top 10 no está disponible en este momento', 503);
    }
  });

  return router;
}

module.exports = { leaderboardRouter };
