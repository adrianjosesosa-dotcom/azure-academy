# ⏳ App `countdown`: cuenta regresiva para Año Nuevo

Página web en Node.js que muestra los **días, horas, minutos y segundos** que faltan para el próximo 1 de enero a las 00:00, según la hora local de quien la visita. Al llegar a cero lanza confeti y empieza la cuenta del año siguiente.

> 📘 Cómo desplegarla en Azure App Service: [Guía de despliegue de las web-apps](../../docs/web-apps.md).

## Estructura

```
countdown/
├── package.json      # "start": "node server.js" · engines node >=22 · sin dependencias
├── server.js         # servidor HTTP: sirve ./public, GET /healthz, escucha en PORT
└── public/
    ├── index.html
    ├── styles.css    # aurora animada, tarjetas de vidrio, dígitos animados, responsive
    ├── app.js        # lógica de la cuenta regresiva, estrellas y confeti
    └── favicon.svg
```

## Ejecutar en local

```bash
cd web-apps/countdown
PORT=8080 npm start
# abrir http://localhost:8080
```

| URL | Qué hace |
|---|---|
| `http://localhost:8080/` | La cuenta regresiva |
| `http://localhost:8080/?demo=10` | Modo demo: simula que faltan 10 segundos para ver la celebración |
| `http://localhost:8080/healthz` | Devuelve `{"status":"ok"}` |

## Desplegar

```bash
# Desde la raíz del proyecto (requiere la infraestructura desplegada con ./scripts/deploy.sh dev)
./scripts/deploy-app.sh countdown dev
```

## Detalles

- **Sin dependencias npm:** solo usa `node:http`, `node:fs` y `node:path`.
- **Seguridad:** el servidor envía `Content-Security-Policy` (solo recursos propios), `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy` y `Strict-Transport-Security`, y bloquea el path traversal.
- **HTTPS:** lo pone el front-end de App Service. A `server.js` le llega HTTP interno por `PORT`.
- **Accesibilidad:** respeta `prefers-reduced-motion` y el reloj usa `aria-live`.
