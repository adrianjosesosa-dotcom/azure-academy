// =============================================================================
// Módulo: application-insights
// Propósito: crear un Application Insights "workspace-based": la telemetría de
// la aplicación (requests, dependencias, excepciones, trazas) se guarda en el
// Log Analytics Workspace que se le indique, con su misma retención y tope.
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del recurso. Ej: AJS-CO-EU2-APPI-01')
param name string

@description('Región de Azure (la misma del workspace).')
param location string

@description('Tags que se aplican al recurso.')
param tags object = {}

@description('ID del Log Analytics Workspace donde se guardan los datos.')
param workspaceId string

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: name
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspaceId // modo workspace-based (el clásico está retirado)
    IngestionMode: 'LogAnalytics'
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID del recurso Application Insights.')
output id string = appInsights.id

@description('Nombre del recurso Application Insights.')
output name string = appInsights.name

@description('Connection string: se pasa a la Web App en APPLICATIONINSIGHTS_CONNECTION_STRING.')
output connectionString string = appInsights.properties.ConnectionString
