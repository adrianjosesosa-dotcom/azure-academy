# Monitoreo de las Web Apps (Azure Monitor, Log Analytics y Application Insights)

Cómo se monitorea el App Service del proyecto con el **menor costo posible**. Todos los logs llegan a un solo Log Analytics Workspace, y las dos Web Apps comparten Application Insights:

- `ajs-co-eu2-app-01` (countdown): ✅ desplegada.
- `ajs-co-eu2-app-02` (memory-game): ⏳ pendiente de desplegar.

> ← Volver al [README principal](../README.md) · [Guía de las web-apps](web-apps.md)

## Índice
1. [Qué se monitorea y con qué](#1-qué-se-monitorea-y-con-qué)
2. [Recursos que se crean](#2-recursos-que-se-crean)
3. [Qué llega al workspace](#3-qué-llega-al-workspace)
4. [Verificar que funciona](#4-verificar-que-funciona)
5. [Costos y limpieza](#5-costos-y-limpieza)

---

## 1. Qué se monitorea y con qué

| Nivel | Recurso | Herramienta | Dónde se ve |
|---|---|---|---|
| Infraestructura | App Service Plan | Azure Monitor Metrics (CPU, memoria) | Portal → Plan → Metrics, y la tabla `AzureMetrics` del workspace |
| Contenedor | Las dos Web Apps | Diagnostic settings + Log Stream | Tablas `AppService*` del workspace (columna `_ResourceId` para separar app-01 de app-02), y `az webapp log tail` |
| Aplicación | Código Node.js | Application Insights (agente sin código), uno para las dos apps | Portal → Application Insights (*Application map* muestra cada app como un *cloud role*), y las tablas `App*` del workspace |
| Base de datos | PostgreSQL en `VM-02` | `docker compose logs db` en la VM (incluye `log_connections`) | **No llega al workspace**: la VM no tiene Azure Monitor Agent (decisión de costo) |
| Centralización | Todo lo anterior | Log Analytics Workspace | Portal → Workspace → Logs (KQL) |

Todos los recursos están en el mismo Resource Group, así que `destroy.sh` borra también los datos de monitoreo.

Además, Application Insights crea por su cuenta la regla de alerta **Failure Anomalies - AJS-CO-EU2-APPI-01** (detección inteligente de picos de errores). No está en Bicep, no tiene costo y se borra junto con el RG.

## 2. Recursos que se crean

| Recurso | Nombre | Módulo |
|---|---|---|
| Log Analytics Workspace | `AJS-CO-EU2-LAW-01` | [log-analytics-workspace](../modules/log-analytics-workspace/) |
| Application Insights | `AJS-CO-EU2-APPI-01` | [application-insights](../modules/application-insights/) |
| Diagnostic setting `send-to-law` de cada Web App (app-01 y app-02) | — | [web-app](../modules/web-app/) |
| Alerta *Failure Anomalies* | creada automáticamente por Azure | — (no está en Bicep) |
| Diagnostic setting `send-to-law` del plan | — | [app-service-plan](../modules/app-service-plan/) |

Configuración del workspace (parámetros de [main.bicep](../main.bicep)):

| Parámetro | Valor | Por qué |
|---|---|---|
| `logRetentionInDays` | `30` | Mínimo del workspace; sin costo de retención |
| `logDailyQuotaGb` | `'0.1'` | Si algo genera demasiados logs, la ingesta se corta y el costo no sube |

## 3. Qué llega al workspace

| Origen | Categoría | Tabla | Contenido |
|---|---|---|---|
| Web App | `AppServiceHTTPLogs` | `AppServiceHTTPLogs` | Cada petición HTTP (URL, código, duración) |
| Web App | `AppServiceConsoleLogs` | `AppServiceConsoleLogs` | `console.log` / errores de Node |
| Web App | `AppServiceAppLogs` | `AppServiceAppLogs` | Logs de la aplicación |
| Web App | `AppServicePlatformLogs` | `AppServicePlatformLogs` | Arranque y reinicios del contenedor |
| App Service Plan | `AllMetrics` | `AzureMetrics` | CPU, memoria, cola de peticiones |
| Application Insights | — | `AppRequests`, `AppDependencies`, `AppExceptions`, `AppTraces` | Telemetría de la app |

**No se envían**, para ahorrar ingesta: `AppServiceAuditLogs`, `AppServiceIPSecAuditLogs` y las métricas de la Web App (siguen gratis en Azure Monitor Metrics).

**Log Stream:** la Web App guarda logs en su sistema de archivos con un máximo de **35 MB y 1 día**, solo para que funcione `az webapp log tail`.

## 4. Verificar que funciona

1. Desplegar: `./scripts/deploy.sh dev` y `./scripts/deploy-app.sh countdown dev` (y `memory-game` si ya está su BD).
2. Generar tráfico con [generate-traffic.sh](../scripts/generate-traffic.sh). Por defecto envía 300 peticiones (concurrencia 5) con una mezcla de respuestas 200, 404, 405 y 403/400:
   ```bash
   ./scripts/generate-traffic.sh                 # countdown (URL tomada de los outputs del despliegue)
   ./scripts/generate-traffic.sh "" 500 10       # 500 peticiones, 10 en paralelo
   # memory-game: pasar su URL. Las rutas del script son las de countdown,
   # así que en el juego habrá más 404 (sirven igual para ver "Failed requests").
   ./scripts/generate-traffic.sh https://ajs-co-eu2-app-02.azurewebsites.net 100 2
   ```
   Todas las peticiones llevan el User-Agent `azure-academy-traffic-generator`.
3. Esperar de **2 a 5 minutos** (la primera ingesta puede tardar hasta 10).
4. Portal → `AJS-CO-EU2-LAW-01` → **Logs**, y ejecutar:

```kusto
// Peticiones HTTP que vio App Service
AppServiceHTTPLogs
| project TimeGenerated, CsMethod, CsUriStem, ScStatus, TimeTaken
| order by TimeGenerated desc
| take 20

// Peticiones por Web App (app-01 = countdown, app-02 = memory-game)
AppServiceHTTPLogs
| extend app = tolower(tostring(split(_ResourceId, "/")[-1]))
| summarize peticiones = count(), errores = countif(ScStatus >= 400) by app

// Juego de memoria: llamadas a la API (partidas, volteos, puntajes, Top 10)
AppServiceHTTPLogs
| where _ResourceId endswith "ajs-co-eu2-app-02"
| where CsUriStem startswith "/api/"
| extend ruta = replace_regex(CsUriStem, @"/api/games/[^/]+/", "/api/games/:id/")
| summarize count() by CsMethod, ruta, ScStatus

// Solo el tráfico generado por el script, por código y minuto
AppServiceHTTPLogs
| where UserAgent has "azure-academy-traffic-generator"
| summarize count() by ScStatus, bin(TimeGenerated, 1m)

// Peticiones de Application Insights por código, en gráfico
AppRequests
| summarize count() by ResultCode, bin(TimeGenerated, 1m)
| render timechart

// Salida de console.log
AppServiceConsoleLogs
| project TimeGenerated, ResultDescription
| order by TimeGenerated desc
| take 20

// Telemetría de Application Insights
AppRequests
| summarize peticiones = count(), duracionMs = avg(DurationMs) by Name
| order by peticiones desc

// Métricas del App Service Plan
AzureMetrics
| where ResourceProvider == "MICROSOFT.WEB"
| summarize avg(Average) by MetricName, bin(TimeGenerated, 5m)

// Cuánto se está ingiriendo (MB por tabla, últimas 24 h)
Usage
| where TimeGenerated > ago(24h)
| summarize MB = sum(Quantity) by DataType
| order by MB desc
```

5. Portal → Web App → **Application Insights**: debe decir *Enabled*.
6. Logs en vivo: `az webapp log tail -g AJS-CO-EU2-RG-01 -n ajs-co-eu2-app-01` (o `-n ajs-co-eu2-app-02` para el juego: ahí aparecen los avisos de conexión a PostgreSQL).
7. Logs de PostgreSQL: en la VM, `cd ~/memory-game-db && docker compose logs --tail 50 db` ([memory-game.md §7](memory-game.md#7-operación-consultas-respaldos-y-mantenimiento)).

## 5. Costos y limpieza

| Concepto | Costo en el laboratorio |
|---|---|
| Ingesta en el workspace | 0 USD (los primeros 5 GB/mes son gratis; el tope es 0.1 GB/día ≈ 3 GB/mes) |
| Retención de 30 días | 0 USD |
| Application Insights | 0 USD (cobra la ingesta del workspace) |
| Métricas en Azure Monitor | 0 USD |

- El costo del ambiente está en el **cómputo**: el plan B1 (~13 USD/mes, se cobra 24/7), las dos VMs (bastion y PostgreSQL) y el NAT Gateway opcional. Resumen en el [README](../README.md#cómo-queda-en-azure-después-del-despliegue-completo).
- Con dos Web Apps la ingesta sigue muy por debajo del tope de 0.1 GB/día con tráfico de laboratorio. Si se alcanza, la ingesta se corta hasta el día siguiente (no sube el costo).
- Recomendado: crear un **Budget** en Cost Management (gratis) con aviso por correo.
- **Limpieza:** `./scripts/destroy.sh dev` purga el workspace con `--force` (sin los 14 días de soft-delete) y luego borra el Resource Group con todo lo demás.
