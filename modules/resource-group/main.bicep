// =============================================================================
// Módulo: resource-group
// Propósito: crear un Resource Group (contenedor lógico de recursos en Azure).
// Scope: suscripción (un Resource Group se crea "dentro" de una suscripción).
// =============================================================================

// Este módulo se despliega a nivel de suscripción, no de resource group.
targetScope = 'subscription'

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del Resource Group. Ej: AJS-CO-EU2-RG-01')
param name string

@description('Región de Azure donde se guarda la metadata del Resource Group. Ej: eastus2')
param location string

@description('Tags (etiquetas) que se aplican al Resource Group.')
param tags object = {}

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource resourceGroup 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: name
  location: location
  tags: tags
}

// ---------------------------------------------------------------------------
// Outputs: valores que otros módulos o el usuario pueden necesitar
// ---------------------------------------------------------------------------
@description('Nombre del Resource Group creado.')
output name string = resourceGroup.name

@description('ID completo del Resource Group.')
output id string = resourceGroup.id
