// =============================================================================
// config.js — Lee y valida la configuración desde variables de entorno
// -----------------------------------------------------------------------------
// En Azure las define Bicep como app settings de la Web App (main.bicep).
// En local se pueden pasar en la línea de comandos o con docker-compose.dev.yml.
//
//   PORT              Puerto HTTP (App Service lo define; por defecto 8080)
//   PGHOST            IP/host de PostgreSQL. Vacío = juego sin Top 10
//   PGPORT            Puerto de PostgreSQL (5432)
//   PGDATABASE        Base de datos (memory_game)
//   PGUSER            Rol de la app (memory_app: solo SELECT e INSERT)
//   PGPASSWORD        Contraseña del rol
//   PG_CA_CERT_B64    Certificado del servidor PostgreSQL en base64 → TLS verificado
//   PGSSLMODE         verify | require | disable  (por defecto: verify si hay
//                     certificado, require si no; "disable" solo para desarrollo local)
// =============================================================================
'use strict';

function readInt(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw === '') return fallback;
  const value = Number.parseInt(raw, 10);
  if (!Number.isInteger(value) || value <= 0) {
    throw new Error(`La variable ${name} debe ser un entero positivo (recibido: "${raw}")`);
  }
  return value;
}

function readCaCert() {
  const b64 = (process.env.PG_CA_CERT_B64 || '').trim();
  if (!b64) return '';
  const pem = Buffer.from(b64, 'base64').toString('utf8');
  if (!pem.includes('-----BEGIN CERTIFICATE-----')) {
    throw new Error('PG_CA_CERT_B64 no contiene un certificado PEM válido (usa: base64 -w0 server.crt)');
  }
  return pem;
}

function loadConfig() {
  const ca = readCaCert();
  const sslMode = (process.env.PGSSLMODE || (ca ? 'verify' : 'require')).toLowerCase();
  if (!['verify', 'require', 'disable'].includes(sslMode)) {
    throw new Error(`PGSSLMODE debe ser verify, require o disable (recibido: "${sslMode}")`);
  }
  if (sslMode === 'verify' && !ca) {
    throw new Error('PGSSLMODE=verify requiere PG_CA_CERT_B64');
  }

  const nodeEnv = process.env.NODE_ENV || 'development';

  return Object.freeze({
    port: readInt('PORT', 8080),
    nodeEnv,
    isProduction: nodeEnv === 'production',
    db: Object.freeze({
      enabled: Boolean(process.env.PGHOST),
      host: process.env.PGHOST || '',
      port: readInt('PGPORT', 5432),
      database: process.env.PGDATABASE || 'memory_game',
      user: process.env.PGUSER || 'memory_app',
      password: process.env.PGPASSWORD || '',
      sslMode,
      ca,
    }),
  });
}

module.exports = { loadConfig };
