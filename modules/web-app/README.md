# 🌐 Módulo `web-app`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea una **Web App Linux** (por defecto Node.js 22 LTS) dentro de un App Service Plan, accesible **solo por HTTPS** en `https://<nombre>.azurewebsites.net`, y deshabilita las credenciales básicas de publicación (FTP/SCM).

Opcionalmente:
- Conecta la salida de la app a una subnet con **VNet Integration**.
- Recibe app settings **secretos** sin dejarlos en el historial de despliegues.

En el proyecto se usa dos veces: `ajs-co-eu2-app-01` (countdown) y `ajs-co-eu2-app-02` (memory-game, con VNet Integration).

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| Web App | `Microsoft.Web/sites` | 2024-04-01 |
| Política credenciales FTP (`allow: false`) | `Microsoft.Web/sites/basicPublishingCredentialsPolicies` | 2024-04-01 |
| Política credenciales SCM (`allow: false`) | `Microsoft.Web/sites/basicPublishingCredentialsPolicies` | 2024-04-01 |
| Logs en sistema de archivos (35 MB, 1 día) | `Microsoft.Web/sites/config` (`logs`) | 2024-04-01 |
| Diagnostic setting `send-to-law` (si hay workspace) | `Microsoft.Insights/diagnosticSettings` | 2021-05-01-preview |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre **global** (forma el hostname) |
| `location` | string | ✅ | — | Región (la del plan) |
| `tags` | object | ❌ | `{}` | Tags |
| `appServicePlanId` | string | ✅ | — | ID del App Service Plan |
| `linuxFxVersion` | string | ❌ | `NODE\|22-lts` | Runtime (`az webapp list-runtimes --os linux`) |
| `appSettings` | object | ❌ | `{}` | Variables de entorno adicionales (aquí van las de App Insights) |
| `logAnalyticsWorkspaceId` | string | ❌ | `''` | Workspace que recibe `AppServiceHTTPLogs`, `ConsoleLogs`, `AppLogs` y `PlatformLogs`. Vacío = sin diagnostic setting |
| `secureAppSettings` | object (`@secure`) | ❌ | `{}` | App settings con secretos (contraseñas). No quedan en el historial de despliegues |
| `vnetSubnetId` | string | ❌ | `''` | Subnet delegada a `Microsoft.Web/serverFarms` para **VNet Integration**. Solo el tráfico a IPs privadas sale por la VNet (`vnetRouteAllEnabled: false`). Vacío = sin integración |

Siempre se agrega `SCM_DO_BUILD_DURING_DEPLOYMENT=true` (ejecuta `npm install` al desplegar).

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID de la Web App |
| `name` | Nombre de la Web App |
| `defaultHostName` | `<nombre>.azurewebsites.net` |
| `url` | `https://<nombre>.azurewebsites.net` |

## 🚀 Ejemplo de uso
Web App pública sin VNet (countdown):
```bicep
module webApp 'modules/web-app/main.bicep' = {
  name: 'deploy-webapp'
  params: {
    name: 'ajs-co-eu2-app-01'
    location: 'eastus2'
    appServicePlanId: asp.outputs.id
    appSettings: { NODE_ENV: 'production' }
  }
}
```

Web App con VNet Integration y un secreto (memory-game):
```bicep
module memoryGameApp 'modules/web-app/main.bicep' = {
  name: 'deploy-webapp-memory-game'
  params: {
    name: 'ajs-co-eu2-app-02'
    location: 'eastus2'
    appServicePlanId: asp.outputs.id
    vnetSubnetId: vnet.outputs.subnetIds['AJS-CO-EU2-SNET-03']   // subnet delegada
    appSettings: { NODE_ENV: 'production', PGHOST: '10.10.12.10', PGUSER: 'memory_app' }
    secureAppSettings: { PGPASSWORD: memoryGameDbPassword }        // parámetro @secure
  }
}
```

## 📝 Notas
| Configuración | Efecto |
|---|---|
| `httpsOnly: true` | HTTP 80 responde 301 → HTTPS 443 |
| `minTlsVersion: '1.2'` | Rechaza TLS 1.0/1.1 |
| `ftpsState: 'Disabled'` + políticas `allow: false` | Sin FTP ni usuario/contraseña: solo se despliega con `az login` |
| `alwaysOn: true` | La app no se descarga por inactividad (requiere B1 o superior) |
| `virtualNetworkSubnetId` + `vnetRouteAllEnabled: false` | Con `vnetSubnetId`: solo el tráfico a IPs privadas sale por la VNet; Internet sigue saliendo directo |

- La subnet de VNet Integration debe estar **delegada** a `Microsoft.Web/serverFarms` y no puede tener VMs. Todas las apps de un mismo plan que la usen deben usar la **misma** subnet.

- ⚠️ El nombre debe ser **único en todo Azure**; si está ocupado el despliegue falla con `Conflict`/`SiteAlreadyExists`.
- La app debe escuchar en `process.env.PORT` y tener `"start"` en `package.json`.
- Guía completa de despliegue: [docs/web-apps.md](../../docs/web-apps.md).
