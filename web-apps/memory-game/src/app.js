// =============================================================================
// app.js — Aplicación Express: seguridad, API del juego y archivos estáticos
// -----------------------------------------------------------------------------
// Se exporta como función (createApp) para poder probarla sin abrir la BD real.
// =============================================================================
'use strict';

const path = require('node:path');
const express = require('express');
const helmet = require('helmet');
const { rateLimit, ipKeyGenerator } = require('express-rate-limit');

const { gamesRouter } = require('./routes/games');
const { leaderboardRouter } = require('./routes/leaderboard');
const { healthRouter } = require('./routes/health');
const { GameError } = require('./game/engine');

const PUBLIC_DIR = path.join(__dirname, '..', 'public');

/**
 * App Service envía la IP del cliente en X-Forwarded-For, a veces con el puerto
 * ("203.0.113.5:51234"). Se quita el puerto para que el rate limit sea por IP.
 */
function clientIp(req) {
  const ip = req.ip || req.socket.remoteAddress || 'unknown';
  const ipv4WithPort = /^(\d{1,3}(?:\.\d{1,3}){3}):\d+$/.exec(ip);
  if (ipv4WithPort) return ipv4WithPort[1];
  const ipv6WithPort = /^\[([0-9a-f:.]+)\]:\d+$/i.exec(ip);
  return ipv6WithPort ? ipv6WithPort[1] : ip;
}

function limiter(windowMs, limit) {
  return rateLimit({
    windowMs,
    limit,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    keyGenerator: (req) => ipKeyGenerator(clientIp(req)),
    message: { error: 'rate_limited', message: 'Demasiadas peticiones, espera un momento' },
  });
}

/**
 * @param {object} deps
 * @param {object} deps.scoresRepo  repositorio de puntajes (db/scores.repo.js)
 * @param {object} deps.sessions    almacén de partidas (game/sessions.js)
 * @param {boolean} [deps.isProduction]
 * @param {object} [deps.logger]
 */
function createApp({ scoresRepo, sessions, isProduction = false, logger = console }) {
  const app = express();

  // Detrás del front-end de App Service (1 proxy): req.ip = IP real del cliente
  app.set('trust proxy', 1);
  app.disable('x-powered-by');

  // --- Cabeceras de seguridad (CSP estricta: solo recursos propios) ---------
  app.use(
    helmet({
      contentSecurityPolicy: {
        useDefaults: false,
        directives: {
          defaultSrc: ["'self'"],
          scriptSrc: ["'self'"],
          styleSrc: ["'self'"],
          imgSrc: ["'self'", 'data:'],
          connectSrc: ["'self'"],
          fontSrc: ["'self'"],
          objectSrc: ["'none'"],
          baseUri: ["'self'"],
          formAction: ["'self'"],
          frameAncestors: ["'none'"],
        },
      },
      strictTransportSecurity: { maxAge: 31_536_000, includeSubDomains: true },
      referrerPolicy: { policy: 'no-referrer' },
    }),
  );

  // --- Health check (sin rate limit: lo usa App Service y los scripts) ------
  app.use('/healthz', healthRouter({ scoresRepo }));

  // --- API ------------------------------------------------------------------
  const api = express.Router();
  api.use(limiter(60_000, 300)); // tope general por IP
  api.use(express.json({ limit: '1kb', strict: true }));
  api.use((req, res, next) => {
    res.set('Cache-Control', 'no-store');
    next();
  });
  api.use('/games', gamesRouter({ sessions, scoresRepo, logger, limiter }));
  api.use('/leaderboard', leaderboardRouter({ scoresRepo, logger }));
  api.use((req, res) => res.status(404).json({ error: 'not_found', message: 'Ruta no encontrada' }));
  app.use('/api', api);

  // --- Archivos estáticos ----------------------------------------------------
  app.use(
    express.static(PUBLIC_DIR, {
      index: 'index.html',
      maxAge: '1h',
      setHeaders(res, filePath) {
        if (filePath.endsWith('.html')) res.set('Cache-Control', 'no-cache');
      },
    }),
  );
  app.use((req, res) => res.status(404).type('text/plain').send('Not Found'));

  // --- Errores: nunca se envía el stack trace al navegador -----------------
  // eslint-disable-next-line no-unused-vars
  app.use((err, req, res, next) => {
    if (err instanceof GameError) {
      return res.status(err.status).json({ error: err.code, message: err.message });
    }
    if (err.type === 'entity.parse.failed' || err.type === 'entity.too.large') {
      return res.status(400).json({ error: 'bad_request', message: 'Cuerpo JSON inválido' });
    }
    logger.error('Error no controlado:', isProduction ? err.message : err);
    return res.status(500).json({ error: 'internal_error', message: 'Error interno' });
  });

  return app;
}

module.exports = { createApp, clientIp };
