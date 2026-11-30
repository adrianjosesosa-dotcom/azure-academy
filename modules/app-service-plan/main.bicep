// =============================================================================
// Módulo: app-service-plan
// Propósito: crear un App Service Plan Linux (la capacidad de cómputo donde
// corren las Web Apps: CPU, RAM, SO e instancias). Es lo que se paga.
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del App Service Plan. Ej: AJS-CO-EU2-ASP-01')
param name string

@description('Región de Azure donde se crea el plan.')
param location string

@description('Tags que se aplican al plan.')
param tags object = {}

@description('SKU (tamaño y precio) del plan. B1 = Basic, 1 vCPU / 1.75 GB.')
@allowed(['F1', 'B1', 'B2', 'B3', 'P0v3', 'P1v3'])
param skuName string = 'B1'

@description('Número de instancias (máquinas) del plan.')
@minValue(1)
@maxValue(3)
param capacity int = 1

@description('ID del Log Analytics Workspace al que se envían las métricas. Vacío = sin diagnostic setting.')
param logAnalyticsWorkspaceId string = ''

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource plan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: name
  location: location
  tags: tags
  kind: 'linux'
  sku: {
    name: skuName
    capacity: capacity
  }
  properties: {
    reserved: true // obligatorio para que el plan sea Linux
  }
}

// ---------------------------------------------------------------------------
// Diagnostic setting: el plan no tiene categorías de logs, solo métricas.
// Con 1 instancia el volumen de AllMetrics es mínimo.
// ---------------------------------------------------------------------------
resource diagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = if (!empty(logAnalyticsWorkspaceId)) {
  name: 'send-to-law'
  scope: plan
  properties: {
    workspaceId: logAnalyticsWorkspaceId
    metrics: [
      { category: 'AllMetrics', enabled: true }
    ]
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID del App Service Plan (se pasa a la Web App en appServicePlanId).')
output id string = plan.id

@description('Nombre del App Service Plan.')
output name string = plan.name
