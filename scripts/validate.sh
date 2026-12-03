#!/usr/bin/env bash
# =============================================================================
# validate.sh — Valida la plantilla SIN desplegar nada.
# -----------------------------------------------------------------------------
# Pasos:
#   1. az bicep build   → compila main.bicep (detecta errores de sintaxis)
#   2. az bicep lint    → revisa buenas prácticas
#   3. az deployment sub validate → Azure valida la plantilla con tus parámetros
#                                   (no crea recursos)
# Uso:   ./scripts/validate.sh [ambiente]      (por defecto: dev)
# =============================================================================
set -euo pipefail   # salir ante cualquier error o variable no definida

# --- Ir a la raíz del proyecto (la carpeta padre de scripts/) ---------------
cd "$(dirname "$0")/.."

# --- Ambiente y archivo de parámetros ---------------------------------------
ENVIRONMENT="${1:-dev}"
PARAMS_FILE="environments/${ENVIRONMENT}.bicepparam"
LOCATION="${LOCATION:-eastus2}"   # región donde Azure guarda la metadata del despliegue
DEPLOYMENT_NAME="azcourse-${ENVIRONMENT}"

if [[ ! -f "$PARAMS_FILE" ]]; then
  echo "❌ No existe $PARAMS_FILE"; exit 1
fi

# --- Variables de entorno que lee el .bicepparam ----------------------------
# Clave SSH: si no está definida, se busca en ~/.ssh
if [[ -z "${SSH_PUBLIC_KEY:-}" ]]; then
  for key in ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub; do
    [[ -f "$key" ]] && export SSH_PUBLIC_KEY="$(cat "$key")" && break
  done
fi
: "${SSH_PUBLIC_KEY:?❌ Define SSH_PUBLIC_KEY o crea una clave con: ssh-keygen -t ed25519}"
: "${ALLOWED_SSH_IP:?❌ Define ALLOWED_SSH_IP. Ej: export ALLOWED_SSH_IP=\"\$(curl -s https://api.ipify.org)/32\"}"
: "${MEMORY_GAME_DB_PASSWORD:?❌ Define MEMORY_GAME_DB_PASSWORD (rol memory_app de PostgreSQL). Ej: export MEMORY_GAME_DB_PASSWORD=\"\$(openssl rand -base64 24 | tr -d '/+=')\"}"
[[ -n "${MEMORY_GAME_DB_CA_CERT:-}" ]] || echo "⚠️  MEMORY_GAME_DB_CA_CERT vacío: memory-game usará TLS sin verificar el certificado (normal antes de configurar la VM; ver docs/memory-game.md)."

# --- 1. Compilar -------------------------------------------------------------
echo "🔨 1/3 Compilando main.bicep..."
az bicep build --file main.bicep --stdout > /dev/null

# --- 2. Linter ---------------------------------------------------------------
echo "🧹 2/3 Ejecutando linter..."
az bicep lint --file main.bicep

# --- 3. Validación en Azure (no crea nada) -----------------------------------
echo "☁️  3/3 Validando en Azure (ambiente: $ENVIRONMENT)..."
az deployment sub validate \
  --name "$DEPLOYMENT_NAME" \
  --location "$LOCATION" \
  --parameters "$PARAMS_FILE" \
  --output none

echo "✅ Validación correcta para '$ENVIRONMENT'"
