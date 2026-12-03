// =============================================================================
// routes/games.js — API de partidas
// -----------------------------------------------------------------------------
//   GET  /api/games/levels           niveles disponibles
//   POST /api/games         {level}  crea una partida → { gameId, size, ... }
//   POST /api/games/:id/flip {index} voltea una carta → símbolo, pareja, fin
//   POST /api/games/:id/score {name} guarda el nombre (solo si entró al Top 10)
// =============================================================================
'use strict';

const express = require('express');
const { getLevel, publicLevels } = require('../game/levels');
const { GameError } = require('../game/engine');

// Letras (con tildes y ñ), números, espacio, guion bajo, punto y guion. 1-20 caracteres.
// La tabla tiene un CHECK equivalente (db/init.sql) como segunda barrera.
const NAME_PATTERN = /^[\p{L}\p{N} _.-]{1,20}$/u;

/** Limpia y valida el nombre del jugador. Devuelve null si no es válido. */
function normalizeName(raw) {
  if (typeof raw !== 'string') return null;
  const name = raw.normalize('NFC').trim().replace(/\s+/g, ' ');
  return NAME_PATTERN.test(name) ? name : null;
}

function gamesRouter({ sessions, scoresRepo, logger, limiter }) {
  const router = express.Router();

  function loadGame(req) {
    const game = sessions.get(req.params.id);
    if (!game) throw new GameError('game_not_found', 'La partida no existe o caducó', 404);
    return game;
  }

  router.get('/levels', (req, res) => {
    res.json({ levels: publicLevels(), leaderboard: scoresRepo.available });
  });

  router.post('/', limiter(60_000, 30), (req, res) => {
    const level = getLevel(req.body?.level);
    if (!level) throw new GameError('invalid_level', 'Nivel inválido: usa facil, intermedio o dificil');
    const game = sessions.create(level);
    res.status(201).json(game.toPublic());
  });

  router.post('/:id/flip', async (req, res) => {
    const game = loadGame(req);
    const result = game.flip(req.body?.index);

    if (result.finished) {
      // ¿Entra al Top 10? Si la BD no responde, la partida termina igual (sin ranking)
      result.leaderboard = scoresRepo.available;
      result.qualifies = false;
      if (scoresRepo.available) {
        try {
          game.qualifies = await scoresRepo.qualifies(game.level.id, game.score);
          result.qualifies = game.qualifies;
        } catch (err) {
          logger.error('No se pudo consultar el Top 10:', err.message);
          result.leaderboard = false;
        }
      }
    }
    res.json(result);
  });

  router.post('/:id/score', limiter(60_000, 10), async (req, res) => {
    const game = loadGame(req);
    if (!game.finished) throw new GameError('game_not_finished', 'La partida no ha terminado', 409);
    if (game.scoreSubmitted) throw new GameError('already_submitted', 'El puntaje ya se guardó', 409);
    if (!game.qualifies) throw new GameError('not_qualified', 'El puntaje no entra en el Top 10', 403);

    const name = normalizeName(req.body?.name);
    if (!name) {
      throw new GameError(
        'invalid_name',
        'Nombre inválido: 1 a 20 letras, números, espacios, punto, guion o guion bajo',
      );
    }

    // Se vuelve a comprobar: el Top 10 pudo cambiar mientras escribía el nombre
    if (!(await scoresRepo.qualifies(game.level.id, game.score))) {
      game.qualifies = false;
      throw new GameError('not_qualified', 'Otro jugador te superó mientras escribías tu nombre', 403);
    }

    game.scoreSubmitted = true; // antes del INSERT: evita doble envío concurrente
    try {
      await scoresRepo.insert({
        level: game.level.id,
        name,
        score: game.score,
        moves: game.moves,
        seconds: game.seconds,
      });
    } catch (err) {
      game.scoreSubmitted = false;
      throw err;
    }

    const top = await scoresRepo.getTop(game.level.id);
    sessions.delete(game.id);
    res.status(201).json({ level: game.level.id, top });
  });

  return router;
}

module.exports = { gamesRouter, normalizeName, NAME_PATTERN };
