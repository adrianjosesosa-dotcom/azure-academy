-- =============================================================================
-- init.sql — Crea la base de datos del juego de memoria (ejecutar UNA sola vez)
-- -----------------------------------------------------------------------------
-- Crea:
--   - Rol memory_app (lo usa la Web App): solo SELECT e INSERT en scores.
--   - Base de datos memory_game (dueño: postgres).
--   - Tabla scores con CHECKs (segunda barrera de validación) e índice de ranking.
--
-- Uso en la VM (desde la carpeta donde está docker-compose.yml):
--   docker compose exec -T -u postgres db \
--     psql -v app_password="$MEMORY_GAME_DB_PASSWORD" -f - < init.sql
--
-- La contraseña se pasa como variable de psql: no queda escrita en este archivo
-- ni en el historial de la base de datos (se guarda como hash SCRAM-SHA-256).
-- Guía: docs/memory-game.md
-- =============================================================================

\set ON_ERROR_STOP on

\if :{?app_password}
\else
  \echo '❌ Falta la contraseña: psql -v app_password="..." -f init.sql'
  \quit
\endif

-- --- Rol de la aplicación (mínimo privilegio) ---------------------------------
SET password_encryption = 'scram-sha-256';
CREATE ROLE memory_app WITH LOGIN PASSWORD :'app_password'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION
  CONNECTION LIMIT 20;

-- --- Base de datos ----------------------------------------------------------
CREATE DATABASE memory_game OWNER postgres ENCODING 'UTF8' TEMPLATE template0;
REVOKE ALL ON DATABASE memory_game FROM PUBLIC;
GRANT CONNECT ON DATABASE memory_game TO memory_app;

\connect memory_game

REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO memory_app;

-- --- Tabla de puntajes --------------------------------------------------------
CREATE TABLE scores (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  level       varchar(10) NOT NULL CHECK (level IN ('facil', 'intermedio', 'dificil')),
  player_name varchar(20) NOT NULL
              CHECK (player_name ~ '^[[:alnum:] _.-]{1,20}$' AND player_name = btrim(player_name)),
  score       integer     NOT NULL CHECK (score >= 0),
  moves       integer     NOT NULL CHECK (moves > 0),
  duration_s  integer     NOT NULL CHECK (duration_s >= 0),
  created_at  timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE scores IS 'Top 10 por nivel del juego de memoria';

-- Ranking por nivel: mayor puntaje primero; en empate, el más antiguo
CREATE INDEX scores_rank_idx ON scores (level, score DESC, created_at ASC);

-- --- Permisos de la app: SOLO leer e insertar (no UPDATE, DELETE ni DDL) --------
GRANT SELECT, INSERT ON scores TO memory_app;

\echo '✅ Base de datos memory_game lista (rol memory_app: SELECT, INSERT en scores)'
