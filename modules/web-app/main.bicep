// =============================================================================
// Módulo: web-app
// Propósito: crear una Web App Linux (Node.js) dentro de un App Service Plan,
// accesible SOLO por HTTPS en https://<nombre>.azurewebsites.net
// Por defecto sin integración de red (corre en la red administrada por Azure).
// Opcional: VNet Integration (vnetSubnetId) para que la app llegue a recursos
// privados de la VNet. Solo el tráfico a IPs privadas (RFC1918) sale por la VNet.
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre de la Web App. Es un nombre DNS GLOBAL: <nombre>.azurewebsites.net')
@minLength(2)
@maxLength(60)
param name string

@description('Región de Azure (la misma del App Service Plan).')
param location string

@description('Tags que se aplican a la Web App.')
param tags object = {}

@description('ID del App Service Plan donde corre la app.')
param appServicePlanId string

@description('Runtime Linux. Ver opciones: az webapp list-runtimes --os linux')
param linuxFxVersion string = 'NODE|22-lts'

@description('App settings adicionales (variables de entorno). Ej: { NODE_ENV: \'production\' }')
param appSettings object = {}

@description('App settings con secretos (contraseñas). @secure: no quedan en el historial de despliegues.')
@secure()
param secureAppSettings object = {}

@description('ID del Log Analytics Workspace al que se envían los logs. Vacío = sin diagnostic setting.')
param logAnalyticsWorkspaceId string = ''

@description('ID de la subnet (delegada a Microsoft.Web/serverFarms) para VNet Integration. Vacío = sin integración.')
param vnetSubnetId string = ''

// Variables de entorno: compilar en el despliegue (npm install) + las que se pasen
var allAppSettings = union({ SCM_DO_BUILD_DURING_DEPLOYMENT: 'true' }, appSettings, secureAppSettings)

// ---------------------------------------------------------------------------
// Recurso: Web App
// ---------------------------------------------------------------------------
resource site 'Microsoft.Web/sites@2024-04-01' = {
  name: name
  location: location
  tags: tags
  kind: 'app,linux'
  properties: {
    serverFarmId: appServicePlanId
    httpsOnly: true // HTTP 80 → redirect 301 a HTTPS 443
    publicNetworkAccess: 'Enabled'
    // VNet Integration (salida de la app hacia la VNet). null = sin integración.
    virtualNetworkSubnetId: empty(vnetSubnetId) ? null : vnetSubnetId
    siteConfig: {
      // false = solo el tráfico a IPs privadas va por la VNet; Internet sale directo
      vnetRouteAllEnabled: false
      linuxFxVersion: linuxFxVersion
      alwaysOn: true // evita que la app se "duerma" (no disponible en F1)
      ftpsState: 'Disabled' // sin FTP/FTPS
      minTlsVersion: '1.2'
      http20Enabled: true
      appSettings: map(items(allAppSettings), s => { name: s.key, value: string(s.value) })
    }
  }
}

// Sin usuario/contraseña de publicación: solo se despliega con Entra ID (az login)
resource ftpCredentials 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'ftp'
  properties: {
    allow: false
  }
}

resource scmCredentials 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-04-01' = {
  parent: site
  name: 'scm'
  properties: {
    allow: false
  }
}

// ---------------------------------------------------------------------------
// Logs en el sistema de archivos (los usa Log Stream / az webapp log tail).
// Retención mínima para no acumular archivos: 35 MB y 1 día.
// ---------------------------------------------------------------------------
resource logsConfig 'Microsoft.Web/sites/config@2024-04-01' = {
  parent: site
  name: 'logs'
  properties: {
    applicationLogs: {
      fileSystem: {
        level: 'Information'
      }
    }
    httpLogs: {
      fileSystem: {
        enabled: true
        retentionInMb: 35
        retentionInDays: 1
      }
    }
    detailedErrorMessages: {
      enabled: false
    }
    failedRequestsTracing: {
      enabled: false
    }
  }
}

// ---------------------------------------------------------------------------
// Diagnostic setting: envía los logs al Log Analytics Workspace.
// Solo las categorías útiles para el laboratorio (menos ingesta = menos costo).
// Las métricas no se envían: ya están gratis en Azure Monitor Metrics.
// ---------------------------------------------------------------------------
resource diagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(logAnalyticsWorkspaceId)) {
  name: 'send-to-law'
  scope: site
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    logAnalyticsDestinationType: 'Dedicated' // tablas por recurso (AppServiceHTTPLogs, ...)
    logs: [
      { category: 'AppServiceHTTPLogs', enabled: true } // peticiones HTTP
      { category: 'AppServiceConsoleLogs', enabled: true } // stdout/stderr de Node
      { category: 'AppServiceAppLogs', enabled: true } // logs de la aplicación
      { category: 'AppServicePlatformLogs', enabled: true } // arranque y reinicios del contenedor
    ]
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID de la Web App.')
output id string = site.id

@description('Nombre de la Web App.')
output name string = site.name

@description('Hostname público. Ej: ajs-co-eu2-app-01.azurewebsites.net')
output defaultHostName string = site.properties.defaultHostName

@description('URL HTTPS de la aplicación.')
output url string = 'https://${site.properties.defaultHostName}'
