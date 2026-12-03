# 🗄️ Módulo `app-service-plan`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **App Service Plan Linux**: el conjunto de máquinas administradas por Azure (CPU, RAM, SO, número de instancias) sobre el que corren una o varias Web Apps.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| App Service Plan | `Microsoft.Web/serverfarms` | 2024-04-01 |
| Diagnostic setting `send-to-law` con `AllMetrics` (si hay workspace) | `Microsoft.Insights/diagnosticSettings` | 2021-05-01-preview |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del plan |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `skuName` | string | ❌ | `B1` | `F1`, `B1`, `B2`, `B3`, `P0v3`, `P1v3` |
| `capacity` | int | ❌ | `1` | Instancias (1-3) |
| `logAnalyticsWorkspaceId` | string | ❌ | `''` | Workspace que recibe las métricas (el plan no tiene categorías de logs). Vacío = sin diagnostic setting |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID del plan (se pasa a la Web App en `appServicePlanId`) |
| `name` | Nombre del plan |

## 🚀 Ejemplo de uso
```bicep
module asp 'modules/app-service-plan/main.bicep' = {
  name: 'deploy-asp'
  params: {
    name: 'AJS-CO-EU2-ASP-01'
    location: 'eastus2'
    skuName: 'B1'
  }
}
```

## 📝 Notas
- `kind: 'linux'` + `reserved: true` es lo que hace que el plan sea **Linux** (sin `reserved` se crea Windows).
- 💰 El plan **se cobra 24/7** aunque no tenga apps ni tráfico (B1 ≈ 13 USD/mes). Detener la Web App no detiene el cobro.
- `F1` (gratis) no soporta Always On; las dos Web Apps de este proyecto lo usan, así que con `F1` habría que desactivarlo.
- El plan corre en infraestructura de Azure (no en tu VNet). Solo `ajs-co-eu2-app-02` sale hacia la VNet con VNet Integration. Ver [docs/web-apps.md](../../docs/web-apps.md).
