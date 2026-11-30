#!/usr/bin/env bash
# =============================================================================
# generate-traffic.sh — Genera tráfico HTTP hacia la Web App para ver datos
# en Application Insights y en el Log Analytics Workspace.
# -----------------------------------------------------------------------------
# Solo envía peticiones HTTP: no crea ni modifica recursos de Azure.
# Mezcla rutas que responden 200, 404, 405 y 403/400, para que también haya
# datos en "Failed requests". Todas las peticiones llevan el User-Agent
# "azure-academy-traffic-generator", así se pueden filtrar en KQL.
# Volumen por defecto bajo, para no acercarse al tope diario del workspace.
#
# Uso:   ./scripts/generate-traffic.sh [url] [peticiones] [concurrencia] [ambiente]
#        url vacía ("") = output webAppUrl del despliegue azcourse-<ambiente>
#        Ej:  ./scripts/generate-traffic.sh
#             ./scripts/generate-traffic.sh "" 500 10
#             ./scripts/generate-traffic.sh https://ajs-co-eu2-app-01.azurewebsites.net 100 2
# Guía:  docs/monitoring.md
# =============================================================================
set -euo pipefail

# --- Ir a la raíz del proyecto ----------------------------------------------
cd "$(dirname "$0")/.."

# --- Parámetros ----------------------------------------------------------------
URL="${1:-}"
REQUESTS="${2:-300}"
CONCURRENCY="${3:-5}"
ENVIRONMENT="${4:-dev}"
DEPLOYMENT_NAME="azcourse-${ENVIRONMENT}"
DEFAULT_URL="https://ajs-co-eu2-app-01.azurewebsites.net"
MAX_REQUESTS=50000
USER_AGENT="azure-academy-traffic-generator"

# --- Validaciones ----------------------------------------------------------------
for cmd in curl xargs shuf awk; do
  command -v "$cmd" > /dev/null || { echo "❌ Falta '$cmd'."; exit 1; }
done

if ! [[ "$REQUESTS" =~ ^[0-9]+$ ]] || (( REQUESTS < 1 || REQUESTS > MAX_REQUESTS )); then
  echo "❌ 'peticiones' debe ser un número entre 1 y $MAX_REQUESTS (recibido: $REQUESTS)."; exit 1
fi
if ! [[ "$CONCURRENCY" =~ ^[0-9]+$ ]] || (( CONCURRENCY < 1 || CONCURRENCY > 20 )); then
  echo "❌ 'concurrencia' debe ser un número entre 1 y 20 (recibido: $CONCURRENCY)."; exit 1
fi

# --- URL: argumento → output del despliegue → valor por defecto -----------------
if [[ -z "$URL" ]] && command -v az > /dev/null; then
  URL="$(az deployment sub show --name "$DEPLOYMENT_NAME" \
    --query properties.outputs.webAppUrl.value -o tsv 2> /dev/null || true)"
fi
URL="${URL:-$DEFAULT_URL}"
URL="${URL%/}" # sin "/" final

# --- Comprobar que la app responde antes de empezar ---------------------------
echo "🌐 URL:          $URL"
echo "📨 Peticiones:   $REQUESTS  (concurrencia: $CONCURRENCY)"
HEALTH="$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 -A "$USER_AGENT" "$URL/healthz" || true)"
if [[ "$HEALTH" != "200" ]]; then
  echo "❌ $URL/healthz respondió '$HEALTH' (se esperaba 200). ¿La app está desplegada y encendida?"
  exit 1
fi
echo "✅ La app responde. Generando tráfico..."
echo

# --- Una petición: elige una ruta al azar (ponderada) y la envía --------------
# Imprime "<código_http> <segundos>" para el resumen final.
send_request() {
  local n="$1" roll path method="GET" extra=()
  roll=$(( RANDOM % 100 ))

  if   (( roll < 40 )); then path="/"                                     # 40 % → 200
  elif (( roll < 55 )); then path="/healthz"                              # 15 % → 200
  elif (( roll < 75 )); then                                              # 20 % → 200
    local assets=("/app.js" "/styles.css" "/favicon.svg")
    path="${assets[RANDOM % 3]}"
  elif (( roll < 90 )); then path="/no-existe-$n"                         # 15 % → 404
  elif (( roll < 95 )); then path="/"; method="POST"                      #  5 % → 405
  else path="/../etc/passwd"; extra=(--path-as-is)                        #  5 % → 403/400
  fi

  # Pausa aleatoria de 0 a 200 ms para repartir las peticiones en el tiempo
  sleep "0.$(printf '%03d' $(( RANDOM % 200 )))"

  curl -s -o /dev/null -w '%{http_code} %{time_total}\n' \
    --max-time 10 -A "$USER_AGENT" -X "$method" "${extra[@]}" "$TARGET_URL$path" \
    || echo "000 0"
}
export -f send_request
export TARGET_URL="$URL" USER_AGENT

# --- Enviar las peticiones en paralelo ------------------------------------------
START=$(date +%s)
RESULTS="$(seq 1 "$REQUESTS" | xargs -P "$CONCURRENCY" -I{} bash -c 'send_request "$@"' _ {})"
ELAPSED=$(( $(date +%s) - START ))

# --- Resumen ------------------------------------------------------------------------
echo "📊 Resumen ($ELAPSED s)"
echo "$RESULTS" | awk '
  { count[$1]++; total++; time += $2 }
  END {
    printf "   Total:            %d peticiones\n", total
    printf "   Tiempo promedio:  %.0f ms\n", (total ? time / total * 1000 : 0)
    print  "   Por código HTTP:"
    for (c in count) printf "     %s → %d%s\n", c, count[c], (c == "000" ? "  (error de red / timeout)" : "")
  }'

cat <<EOF

⏳ Los datos tardan de 2 a 5 minutos en aparecer (la primera vez, hasta 10).

🔎 Application Insights → Live Metrics, Failures y Performance.
🔎 Log Analytics Workspace → Logs:

   AppServiceHTTPLogs
   | where UserAgent has "$USER_AGENT"
   | summarize count() by ScStatus, bin(TimeGenerated, 1m)

   AppRequests
   | summarize count() by ResultCode, bin(TimeGenerated, 1m)
   | render timechart
EOF
