// =============================================================================
// server.js — Servidor HTTP mínimo para la app "countdown"
// -----------------------------------------------------------------------------
// - Sin dependencias: solo módulos de Node (node:http, node:fs, node:path).
// - Escucha en process.env.PORT (App Service lo define, normalmente 8080).
// - Sirve los archivos estáticos de ./public y expone GET /healthz.
// - HTTPS lo pone el front-end de App Service; aquí llega HTTP interno.
// =============================================================================
'use strict';

const http = require('node:http');
const fs = require('node:fs/promises');
const path = require('node:path');

const PORT = Number(process.env.PORT) || 8080;
const PUBLIC_DIR = path.join(__dirname, 'public');

// Tipos MIME de los archivos que sirve la app
const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.txt': 'text/plain; charset=utf-8',
};

// Cabeceras de seguridad comunes a todas las respuestas
const SECURITY_HEADERS = {
  'Content-Security-Policy':
    "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; " +
    "connect-src 'self'; font-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'",
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'X-Frame-Options': 'DENY',
  'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
};

function send(res, status, body, contentType, extraHeaders = {}) {
  res.writeHead(status, { ...SECURITY_HEADERS, 'Content-Type': contentType, ...extraHeaders });
  res.end(body);
}

const server = http.createServer(async (req, res) => {
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return send(res, 405, 'Method Not Allowed', MIME_TYPES['.txt'], { Allow: 'GET, HEAD' });
  }

  const { pathname } = new URL(req.url, 'http://localhost');

  // Health check (útil para App Service y para verificar el despliegue)
  if (pathname === '/healthz') {
    return send(res, 200, JSON.stringify({ status: 'ok' }), MIME_TYPES['.json'], {
      'Cache-Control': 'no-store',
    });
  }

  // Resolver el archivo dentro de ./public (bloquea path traversal: /../../etc/passwd)
  let filePath;
  try {
    const relative = decodeURIComponent(pathname === '/' ? '/index.html' : pathname);
    filePath = path.resolve(PUBLIC_DIR, '.' + relative);
  } catch {
    return send(res, 400, 'Bad Request', MIME_TYPES['.txt']);
  }
  if (filePath !== PUBLIC_DIR && !filePath.startsWith(PUBLIC_DIR + path.sep)) {
    return send(res, 403, 'Forbidden', MIME_TYPES['.txt']);
  }

  try {
    const data = await fs.readFile(filePath);
    const type = MIME_TYPES[path.extname(filePath).toLowerCase()] || 'application/octet-stream';
    const cache = type.startsWith('text/html') ? 'no-cache' : 'public, max-age=3600';
    send(res, 200, req.method === 'HEAD' ? undefined : data, type, { 'Cache-Control': cache });
  } catch {
    send(res, 404, 'Not Found', MIME_TYPES['.txt']);
  }
});

server.listen(PORT, () => {
  console.log(`countdown escuchando en el puerto ${PORT}`);
});

// App Service envía SIGTERM al reiniciar o escalar: cerrar ordenadamente
process.on('SIGTERM', () => server.close(() => process.exit(0)));
