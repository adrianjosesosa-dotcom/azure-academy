#!/usr/bin/env bash
# =============================================================================
# deploy-app.sh — Publica el código de una app de web-apps/ en SU Web App.
# -----------------------------------------------------------------------------
# ⚠️  Solo para personas. Claude NUNCA debe ejecutar este script (ver CLAUDE.md).
# Requiere la infraestructura ya desplegada con ./scripts/deploy.sh <ambiente>.
# Pasos: lee el output "webApps" (app → Web App) → crea un zip de web-apps/<app>
#        (sin node_modules, tests ni archivos locales) → pide confirmación
#        → az webapp deploy --type zip
# Apps:  countdown   → ajs-co-eu2-app-01
#        memory-game → ajs-co-eu2-app-02
# Uso:   ./scripts/deploy-app.sh [app] [ambiente]   (por defecto: countdown dev)
#        Ej: ./scripts/deploy-app.sh memory-game
# Guía:  docs/web-apps.md · docs/memory-game.md
# =============================================================================
set -euo pipefail

# --- Ir a la raíz del proyecto ----------------------------------------------
cd "$(dirname "$0")/.."

# --- App, ambiente y despliegue de infraestructura --------------------------
APP="${1:-countdown}"
ENVIRONMENT="${2:-dev}"
APP_DIR="web-apps/${APP}"
DEPLOYMENT_NAME="azcourse-${ENVIRONMENT}"

if [[ ! -f "$APP_DIR/package.json" ]]; then
  echo "❌ No existe $APP_DIR/package.json"; exit 1
fi
command -v zip > /dev/null || { echo "❌ Falta 'zip'. Instálalo con: sudo apt-get install -y zip"; exit 1; }

# --- Web App de esta app (output "webApps" del despliegue de infraestructura) --
RG="$(az deployment sub show --name "$DEPLOYMENT_NAME" \
  --query "properties.outputs.resourceGroupName.value" -o tsv 2> /dev/null || true)"

if [[ -z "$RG" ]]; then
  echo "❌ No se encontró el despliegue '$DEPLOYMENT_NAME'."
  echo "   Despliega primero la infraestructura: ./scripts/deploy.sh $ENVIRONMENT"
  exit 1
fi

read -r WEBAPP URL < <(az deployment sub show --name "$DEPLOYMENT_NAME" \
  --query "properties.outputs.webApps.value.\"${APP}\".[name, url]" \
  -o tsv 2> /dev/null | paste -sd ' ') || true

if [[ -z "${WEBAPP:-}" ]]; then
  echo "❌ La app '$APP' no tiene Web App en los outputs de '$DEPLOYMENT_NAME'."
  AVAILABLE="$(az deployment sub show --name "$DEPLOYMENT_NAME" \
    --query "keys(properties.outputs.webApps.value)" -o tsv 2> /dev/null | paste -sd ' ' || true)"
  echo "   Apps disponibles: ${AVAILABLE:-ninguna (¿falta volver a ejecutar ./scripts/deploy.sh?)}"
  exit 1
fi

echo "📦 App:          $APP ($APP_DIR)"
echo "🌐 Web App:      $WEBAPP  (RG: $RG)"
echo "🔗 URL:          $URL"
echo "🔑 Suscripción:  $(az account show --query '[name, id]' -o tsv | paste -sd ' ')"
echo

# --- Empaquetar (sin node_modules, tests, BD ni archivos locales) -----------
# db/ son los archivos de PostgreSQL para la VM: no se suben a App Service.
ZIP_FILE="$(mktemp -d)/${APP}.zip"
trap 'rm -rf "$(dirname "$ZIP_FILE")"' EXIT
(cd "$APP_DIR" && zip -qr "$ZIP_FILE" . \
  -x "node_modules/*" ".env*" "*.log" "test/*" "db/*" "docker-compose*.yml" "Dockerfile" ".dockerignore")
echo "🗜️  Paquete: $(du -h "$ZIP_FILE" | cut -f1)"

# --- Confirmación -------------------------------------------------------------
read -r -p "Are you sure you want to deploy '$APP' to '$WEBAPP'? (y/n) " answer
[[ "$answer" == "y" ]] || { echo "Cancelado."; exit 0; }

# --- Despliegue (Kudu ejecuta npm install y reinicia la app) ----------------
az webapp deploy \
  --resource-group "$RG" \
  --name "$WEBAPP" \
  --src-path "$ZIP_FILE" \
  --type zip

echo
echo "✅ Desplegado. Abre: $URL"
echo "   Health check:  curl $URL/healthz"
