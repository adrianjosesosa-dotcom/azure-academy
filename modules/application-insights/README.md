# 📈 Módulo `application-insights`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **Application Insights workspace-based**: la telemetría de la aplicación (requests, dependencias, excepciones, trazas) se guarda en el Log Analytics Workspace indicado y usa su retención y su tope diario.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| Application Insights | `Microsoft.Insights/components` | 2020-02-02 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del recurso |
| `location` | string | ✅ | — | Región (la del workspace) |
| `tags` | object | ❌ | `{}` | Tags |
| `workspaceId` | string | ✅ | — | ID del Log Analytics Workspace |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID del recurso |
| `name` | Nombre del recurso |
| `connectionString` | Se pasa a la Web App en `APPLICATIONINSIGHTS_CONNECTION_STRING` |

## 🚀 Ejemplo de uso
```bicep
module appi 'modules/application-insights/main.bicep' = {
  name: 'deploy-appi'
  params: {
    name: 'AJS-CO-EU2-APPI-01'
    location: 'eastus2'
    workspaceId: law.outputs.id
  }
}
```

## 📝 Notas
- El modo **clásico** (sin workspace) está retirado; por eso `WorkspaceResourceId` es obligatorio.
- En la Web App se activa con el **agente sin código** (no hay que cambiar `server.js`), usando estas app settings:

| App setting | Valor |
|---|---|
| `APPLICATIONINSIGHTS_CONNECTION_STRING` | output `connectionString` |
| `ApplicationInsightsAgent_EXTENSION_VERSION` | `~3` |
| `XDT_MicrosoftApplicationInsights_Mode` | `default` |

- Los datos quedan en las tablas `AppRequests`, `AppDependencies`, `AppExceptions` y `AppTraces` del workspace.
- Guía de monitoreo: [docs/monitoring.md](../../docs/monitoring.md).
