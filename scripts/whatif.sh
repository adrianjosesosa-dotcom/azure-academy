#!/usr/bin/env bash
# =============================================================================
# whatif.sh — Simula el despliegue y muestra qué se crearía/cambiaría/borraría.
# -----------------------------------------------------------------------------
# "what-if" NO crea, modifica ni borra recursos. Es seguro ejecutarlo siempre.
# Leyenda de la salida:  + crear   ~ modificar   - borrar   = sin cambios
# Uso:   ./scripts/whatif.sh [ambiente]      (por defecto: dev)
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

# --- Simulación --------------------------------------------------------------
echo "🔍 What-if del ambiente '$ENVIRONMENT' (no se despliega nada)..."
az deployment sub what-if \
  --name "$DEPLOYMENT_NAME" \
  --location "$LOCATION" \
  --parameters "$PARAMS_FILE"
