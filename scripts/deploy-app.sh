#!/usr/bin/env bash
# =============================================================================
# deploy-app.sh — Publica el código de una app de web-apps/ en la Web App.
# -----------------------------------------------------------------------------
# ⚠️  Solo para personas. Claude NUNCA debe ejecutar este script (ver CLAUDE.md).
# Requiere la infraestructura ya desplegada con ./scripts/deploy.sh <ambiente>.
# Pasos: lee RG y Web App de los outputs → crea un zip de web-apps/<app>
#        (sin node_modules) → pide confirmación → az webapp deploy --type zip
# Uso:   ./scripts/deploy-app.sh [app] [ambiente]   (por defecto: countdown dev)
# Guía:  docs/web-apps.md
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

# --- Datos de la Web App (outputs del despliegue de infraestructura) --------
read -r RG WEBAPP URL < <(az deployment sub show --name "$DEPLOYMENT_NAME" \
  --query "[properties.outputs.resourceGroupName.value, properties.outputs.webAppName.value, properties.outputs.webAppUrl.value]" \
  -o tsv 2> /dev/null | paste -sd ' ') || true

if [[ -z "${WEBAPP:-}" ]]; then
  echo "❌ No se encontró la Web App en los outputs de '$DEPLOYMENT_NAME'."
  echo "   Despliega primero la infraestructura: ./scripts/deploy.sh $ENVIRONMENT"
  exit 1
fi

echo "📦 App:          $APP ($APP_DIR)"
echo "🌐 Web App:      $WEBAPP  (RG: $RG)"
echo "🔗 URL:          $URL"
echo "🔑 Suscripción:  $(az account show --query '[name, id]' -o tsv | paste -sd ' ')"
echo

# --- Empaquetar (sin node_modules ni archivos locales) ----------------------
ZIP_FILE="$(mktemp -d)/${APP}.zip"
trap 'rm -rf "$(dirname "$ZIP_FILE")"' EXIT
(cd "$APP_DIR" && zip -qr "$ZIP_FILE" . -x "node_modules/*" ".env*" "*.log")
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
