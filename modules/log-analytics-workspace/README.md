# 📚 Módulo `log-analytics-workspace`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **Log Analytics Workspace**: el almacén central de logs del proyecto. A él llegan los diagnostic settings de la Web App y del App Service Plan, y la telemetría de Application Insights. Se consulta con KQL.

Está configurado para **laboratorio**: retención mínima y un tope de ingesta diaria para que el costo no se dispare.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| Log Analytics Workspace | `Microsoft.OperationalInsights/workspaces` | 2023-09-01 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del workspace |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `retentionInDays` | int | ❌ | `30` | Días de retención (30-730) |
| `dailyQuotaGb` | string | ❌ | `'0.1'` | Tope de ingesta diaria en GB (`'-1'` = sin tope) |

`dailyQuotaGb` es string porque Bicep no tiene literales decimales; se convierte con `json()`.

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID del workspace (destino de diagnostic settings y de App Insights) |
| `name` | Nombre del workspace |

## 🚀 Ejemplo de uso
```bicep
module law 'modules/log-analytics-workspace/main.bicep' = {
  name: 'deploy-law'
  params: {
    name: 'AJS-CO-EU2-LAW-01'
    location: 'eastus2'
  }
}
```

## 📝 Notas
- 💰 SKU `PerGB2018`: los primeros **5 GB/mes** de ingesta son gratis y los primeros **31 días** de retención no tienen costo. Un laboratorio no llega a esos límites.
- 🛑 Al llegar a `dailyQuotaGb`, el workspace **deja de recibir datos** hasta el reinicio diario (hora UTC). Es lo esperado: protege el costo.
- 🗑️ Al borrarlo, queda **14 días en soft-delete** y su nombre no se puede reutilizar. [destroy.sh](../../scripts/destroy.sh) lo purga con `--force`.
- Guía de monitoreo: [docs/monitoring.md](../../docs/monitoring.md).
