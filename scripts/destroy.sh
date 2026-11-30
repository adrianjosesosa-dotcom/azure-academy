#!/usr/bin/env bash
# =============================================================================
# destroy.sh — BORRA el Resource Group del ambiente y TODO lo que contiene.
# -----------------------------------------------------------------------------
# ⚠️  Solo para personas. Claude NUNCA debe ejecutar este script (ver CLAUDE.md).
# ⚠️  Irreversible: se pierden la VM, su disco y toda la red.
# Pide escribir el nombre del Resource Group para confirmar.
# Uso:   ./scripts/destroy.sh [ambiente]      (por defecto: dev)
# =============================================================================
set -euo pipefail

ENVIRONMENT="${1:-dev}"
DEPLOYMENT_NAME="azcourse-${ENVIRONMENT}"

# --- Obtener el nombre del RG desde los outputs del despliegue ---------------
RG_NAME="$(az deployment sub show \
  --name "$DEPLOYMENT_NAME" \
  --query properties.outputs.resourceGroupName.value \
  --output tsv 2>/dev/null || true)"

if [[ -z "$RG_NAME" ]]; then
  echo "❌ No se encontró el despliegue '$DEPLOYMENT_NAME' en la suscripción actual."
  echo "   Revisa la suscripción con: az account show"
  exit 1
fi

# --- Mostrar lo que se va a borrar -------------------------------------------
echo "🗑️  Se va a borrar el Resource Group: $RG_NAME"
echo "🔑 Suscripción: $(az account show --query name -o tsv)"
echo "📋 Recursos que contiene:"
az resource list --resource-group "$RG_NAME" --query "[].{tipo:type, nombre:name}" --output table
echo

# --- Confirmación explícita --------------------------------------------------
read -r -p "✋ Escribe el nombre del Resource Group para confirmar: " CONFIRM
if [[ "$CONFIRM" != "$RG_NAME" ]]; then
  echo "↩️  Cancelado. No se borró nada."
  exit 0
fi

# --- Purgar el Log Analytics Workspace ---------------------------------------
# Si se borra junto con el RG, el workspace queda 14 días en soft-delete y su
# nombre no se puede reutilizar. Con --force se borra definitivamente ya.
LAW_NAME="$(az deployment sub show \
  --name "$DEPLOYMENT_NAME" \
  --query properties.outputs.logAnalyticsWorkspaceName.value \
  --output tsv 2>/dev/null || true)"

if [[ -n "$LAW_NAME" ]]; then
  echo "🧹 Purgando el Log Analytics Workspace $LAW_NAME (sin soft-delete)..."
  az monitor log-analytics workspace delete \
    --resource-group "$RG_NAME" \
    --workspace-name "$LAW_NAME" \
    --force true --yes || echo "⚠️  No se pudo purgar $LAW_NAME; se borrará con el RG."
fi

# --- Borrado (tarda unos minutos) --------------------------------------------
echo "⏳ Borrando $RG_NAME..."
az group delete --name "$RG_NAME" --yes

# --- Borrar también el registro del despliegue a nivel de suscripción ---------
az deployment sub delete --name "$DEPLOYMENT_NAME"

echo "✅ Ambiente '$ENVIRONMENT' eliminado."
