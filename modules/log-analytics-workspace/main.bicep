// =============================================================================
// Módulo: log-analytics-workspace
// Propósito: crear un Log Analytics Workspace (LAW), el almacén central donde
// llegan los logs de los recursos (diagnostic settings) y la telemetría de
// Application Insights. Se consulta con KQL.
// Configurado para laboratorio: retención mínima y tope diario de ingesta.
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del workspace. Ej: AJS-CO-EU2-LAW-01')
@minLength(4)
@maxLength(63)
param name string

@description('Región de Azure donde se crea el workspace.')
param location string

@description('Tags que se aplican al workspace.')
param tags object = {}

@description('Días que se guardan los datos. 30 es el mínimo del workspace y no tiene costo de retención.')
@minValue(30)
@maxValue(730)
param retentionInDays int = 30

@description('Tope de ingesta diaria en GB. Al llegar al tope se deja de recibir datos hasta el día siguiente (UTC). -1 = sin tope.')
param dailyQuotaGb string = '0.1'

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource workspace 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018' // pago por uso: los primeros 5 GB/mes son gratis
    }
    retentionInDays: retentionInDays
    workspaceCapping: {
      dailyQuotaGb: json(dailyQuotaGb) // Bicep no tiene literales decimales
    }
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID del workspace (destino de diagnostic settings y de App Insights).')
output id string = workspace.id

@description('Nombre del workspace.')
output name string = workspace.name
