# 🧠 App `memory-game`: juego de memoria con Top 10

Juego de parejas en Node.js con tres niveles: **Fácil 4×4**, **Intermedio 6×6** y **Difícil 8×8**. No hace falta registrarse: solo se pide el nombre si el puntaje entra en el **Top 10 del nivel**, que se guarda en PostgreSQL.

> 🧠 Arquitectura en Azure, seguridad y paso a paso (VM de PostgreSQL, NAT Gateway, despliegue): [docs/memory-game.md](../../docs/memory-game.md)
> 📘 Cómo funciona App Service en el proyecto: [docs/web-apps.md](../../docs/web-apps.md)

## Estructura

```
memory-game/
├── package.json            # "start": "node src/server.js" · deps: express, helmet, express-rate-limit, pg
├── src/
│   ├── server.js           # arranque, PORT, cierre ordenado (SIGTERM)
│   ├── app.js              # Express: helmet (CSP/HSTS), rate limit, API, estáticos, errores
│   ├── config.js           # variables de entorno (PGHOST, PGPASSWORD, PG_CA_CERT_B64...)
│   ├── db/pool.js          # pg.Pool con TLS verificado
│   ├── db/scores.repo.js   # Top 10 e INSERT (consultas parametrizadas)
│   ├── game/levels.js      # niveles y fórmula de puntaje
│   ├── game/engine.js      # tablero (crypto), volteos, movimientos, tiempo y puntaje
│   ├── game/sessions.js    # partidas en memoria con caducidad
│   └── routes/             # games.js, leaderboard.js, health.js
├── public/                 # index.html, app.js (interfaz), styles.css, favicon.svg
├── test/                   # node:test: motor del juego y API
├── docker-compose.dev.yml  # desarrollo local: app + PostgreSQL 16 (sin TLS)
└── db/                     # ← se copia a la VM de PostgreSQL (no se sube a App Service)
    ├── docker-compose.yml  # postgres:16, TLS, datos en /datadisk/postgres/data
    ├── pg_hba.conf         # solo memory_app con TLS desde SNET-03
    ├── init.sql            # BD memory_game, rol memory_app, tabla scores
    ├── .env.example        # contraseña del admin y memoria de PostgreSQL
    └── dev-initdb.sh       # solo para docker-compose.dev.yml
```

## Ejecutar en local

```bash
cd web-apps/memory-game
npm install
npm test                                        # pruebas (sin base de datos)

# Opción A: juego + PostgreSQL con Docker
docker compose -f docker-compose.dev.yml up     # abrir http://localhost:8080
docker compose -f docker-compose.dev.yml down -v

# Opción B: solo el juego, sin Top 10
PORT=8080 npm start
```

| URL | Qué hace |
|---|---|
| `http://localhost:8080/` | El juego |
| `http://localhost:8080/healthz` | `{"status":"ok"}` |
| `http://localhost:8080/healthz?deep=1` | Además comprueba la BD: `db: ok \| error \| not_configured` |

## API

| Método y ruta | Cuerpo | Respuesta |
|---|---|---|
| `GET /api/games/levels` | — | Niveles disponibles y si hay Top 10 |
| `POST /api/games` | `{ "level": "facil" }` | `201 { gameId, level, size, pairs, cards }` |
| `POST /api/games/:id/flip` | `{ "index": 5 }` | Símbolo de la carta. Al voltear la 2.ª carta: `match`, `moves` y, al terminar, `score`, `seconds`, `qualifies` |
| `POST /api/games/:id/score` | `{ "name": "Ana" }` | `201 { level, top }`. Solo si la partida terminó y entró al Top 10 (si no: `403`/`409`) |
| `GET /api/leaderboard?level=dificil` | — | `{ level, top: [{ name, score, moves, seconds, createdAt }] }` |

## Variables de entorno

| Variable | En Azure | Descripción |
|---|---|---|
| `PORT` | la define App Service | Puerto HTTP (por defecto 8080) |
| `PGHOST` / `PGPORT` | `10.10.12.10` / `5432` | PostgreSQL. Si `PGHOST` está vacío, el juego funciona sin Top 10 |
| `PGDATABASE` / `PGUSER` | `memory_game` / `memory_app` | Base de datos y rol con mínimo privilegio |
| `PGPASSWORD` | `MEMORY_GAME_DB_PASSWORD` (parámetro `@secure`) | Contraseña de `memory_app` |
| `PG_CA_CERT_B64` | `MEMORY_GAME_DB_CA_CERT` | Certificado del servidor en base64: TLS verificado |
| `PGSSLMODE` | (no se define) | `verify` (si hay certificado), `require` (si no) o `disable` (solo local) |

## Desplegar

```bash
# Desde la raíz del proyecto, con la infraestructura y la BD listas (docs/memory-game.md)
./scripts/deploy-app.sh memory-game dev
```

## Detalles

- **Antitrampas:** el servidor baraja con `crypto.randomInt`, revela una carta por petición y calcula movimientos, tiempo y puntaje. El navegador no ve el tablero ni envía su puntaje.
- **Puntaje:** `máx(0, base − penalización × intentos fallidos − penalización × segundos)`. Los valores por nivel están en `src/game/levels.js`.
- **Seguridad:** CSP estricta, HSTS, `frame-ancestors 'none'`, rate limit por IP (corrige el `IP:puerto` que envía App Service), JSON de máximo 1 KB, validación del nombre en la app y en la BD, y el Top 10 se pinta con `textContent`.
- **Partidas en memoria:** caducan a los 30 min (60 min en difícil). Pensado para una instancia del plan.
- **Accesibilidad:** las cartas son botones con `aria-label`, el estado usa `aria-live` y se respeta `prefers-reduced-motion`.
