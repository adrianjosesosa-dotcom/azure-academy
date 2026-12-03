// =============================================================================
// routes/health.js — Health check
//   GET /healthz          → {"status":"ok"}                 (la app responde)
//   GET /healthz?deep=1   → {"status":"ok","db":"ok"}       (además, la BD responde)
//                           db: ok | error | not_configured  (503 si es "error")
// =============================================================================
'use strict';

const express = require('express');

function healthRouter({ scoresRepo }) {
  const router = express.Router();

  router.get('/', async (req, res) => {
    res.set('Cache-Control', 'no-store');
    if (req.query.deep !== '1') return res.json({ status: 'ok' });

    if (!scoresRepo.available) return res.json({ status: 'ok', db: 'not_configured' });
    try {
      await scoresRepo.ping();
      return res.json({ status: 'ok', db: 'ok' });
    } catch {
      // No se expone el detalle del error (puede incluir IPs o nombres internos)
      return res.status(503).json({ status: 'degraded', db: 'error' });
    }
  });

  return router;
}

module.exports = { healthRouter };
