// =============================================================================
// db/pool.js — Pool de conexiones a PostgreSQL con TLS
// -----------------------------------------------------------------------------
// - verify:  TLS con verificación del certificado del servidor (recomendado).
//            El certificado tiene SAN=IP:<ip privada>, así que también se valida
//            que el servidor sea el esperado (protege contra MITM en la VNet).
// - require: TLS cifrado pero SIN verificar el certificado (solo mientras no
//            se haya cargado PG_CA_CERT_B64).
// - disable: sin TLS (solo desarrollo local con docker-compose.dev.yml).
// =============================================================================
'use strict';

const { Pool } = require('pg');

function buildSslOptions(db) {
  if (db.sslMode === 'disable') return false;
  if (db.sslMode === 'require') return { rejectUnauthorized: false };
  return { rejectUnauthorized: true, ca: db.ca, minVersion: 'TLSv1.2' };
}

function createPool(db, logger = console) {
  if (!db.enabled) return null;

  if (db.sslMode === 'require') {
    logger.warn('⚠️  PostgreSQL: TLS sin verificar el certificado. Define PG_CA_CERT_B64 para verificarlo.');
  } else if (db.sslMode === 'disable') {
    logger.warn('⚠️  PostgreSQL: conexión SIN TLS (solo para desarrollo local).');
  }

  const pool = new Pool({
    host: db.host,
    port: db.port,
    database: db.database,
    user: db.user,
    password: db.password,
    ssl: buildSslOptions(db),
    max: 5, // B1 + VM pequeña: pocas conexiones bastan
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
    statement_timeout: 5_000,
    application_name: 'memory-game',
  });

  // Un error en una conexión inactiva no debe tumbar el proceso
  pool.on('error', (err) => logger.error('PostgreSQL (conexión inactiva):', err.message));
  return pool;
}

module.exports = { createPool, buildSslOptions };
