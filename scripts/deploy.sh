#!/usr/bin/env bash
# =============================================================================
# deploy.sh — Despliegue REAL en Azure (crea recursos y genera COSTOS).
# -----------------------------------------------------------------------------
# ⚠️  Solo para personas. Claude NUNCA debe ejecutar este script (ver CLAUDE.md).
# Antes de desplegar muestra el what-if y pide confirmación (--confirm-with-what-if).
# Uso:   ./scripts/deploy.sh [ambiente]      (por defecto: dev)
# =============================================================================
set -euo pipefail

# --- Ir a la raíz del proyecto ----------------------------------------------
cd "$(dirname "$0")/.."

# --- Ambiente y archivo de parámetros ---------------------------------------
ENVIRONMENT="${1:-dev}"
PARAMS_FILE="environments/${ENVIRONMENT}.bicepparam"
LOCATION="${LOCATION:-eastus2}"
DEPLOYMENT_NAME="azcourse-${ENVIRONMENT}"

if [[ ! -f "$PARAMS_FILE" ]]; then
  echo "❌ No existe $PARAMS_FILE"; exit 1
fi

# --- Variables de entorno que lee el .bicepparam ----------------------------
if [[ -z "${SSH_PUBLIC_KEY:-}" ]]; then
  for key in ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub; do
    [[ -f "$key" ]] && export SSH_PUBLIC_KEY="$(cat "$key")" && break
  done
fi
: "${SSH_PUBLIC_KEY:?❌ Define SSH_PUBLIC_KEY o crea una clave con: ssh-keygen -t ed25519}"
: "${ALLOWED_SSH_IP:?❌ Define ALLOWED_SSH_IP. Ej: export ALLOWED_SSH_IP=\"\$(curl -s https://api.ipify.org)/32\"}"
: "${MEMORY_GAME_DB_PASSWORD:?❌ Define MEMORY_GAME_DB_PASSWORD (rol memory_app de PostgreSQL). Ej: export MEMORY_GAME_DB_PASSWORD=\"\$(openssl rand -base64 24 | tr -d '/+=')\"}"
[[ -n "${MEMORY_GAME_DB_CA_CERT:-}" ]] || echo "⚠️  MEMORY_GAME_DB_CA_CERT vacío: memory-game usará TLS sin verificar el certificado (normal antes de configurar la VM; ver docs/memory-game.md)."

# --- Mostrar dónde se va a desplegar ----------------------------------------
echo "🚀 Ambiente:     $ENVIRONMENT"
echo "📄 Parámetros:   $PARAMS_FILE"
echo "🔑 Suscripción:  $(az account show --query '[name, id]' -o tsv | paste -sd ' ')"
echo

# --- Despliegue: primero muestra el what-if y pregunta "¿Continuar? (y/n)" ---
az deployment sub create \
  --name "$DEPLOYMENT_NAME" \
  --location "$LOCATION" \
  --parameters "$PARAMS_FILE" \
  --confirm-with-what-if

# --- Mostrar los outputs (IP del bastion, comandos SSH y mount, etc.) --------
echo
echo "📤 Outputs:"
az deployment sub show \
  --name "$DEPLOYMENT_NAME" \
  --query "properties.outputs" \
  --output yaml
