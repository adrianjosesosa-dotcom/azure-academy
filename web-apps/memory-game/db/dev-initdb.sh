#!/usr/bin/env bash
# =============================================================================
# dev-initdb.sh — SOLO desarrollo local (docker-compose.dev.yml).
# La imagen de postgres ejecuta este script la primera vez que crea el clúster:
# corre init.sql con la contraseña de memory_app de la variable APP_PASSWORD.
# En la VM de Azure NO se usa: allí init.sql se ejecuta a mano (docs/memory-game.md).
# =============================================================================
set -euo pipefail
psql -v ON_ERROR_STOP=1 -U postgres -v app_password="$APP_PASSWORD" -f /init/init.sql
