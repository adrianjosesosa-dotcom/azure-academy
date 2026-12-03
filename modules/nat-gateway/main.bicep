// =============================================================================
// Módulo: nat-gateway
// Propósito: crear un NAT Gateway (SKU Standard) con una IP pública.
// Da salida a Internet (solo SALIDA) a las subnets a las que se asocie:
// ningún puerto queda abierto hacia las VMs.
// La asociación con la subnet se hace en el módulo virtual-network (natGatewayId).
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del NAT Gateway. Ej: AJS-CO-EU2-NAT-01')
param name string

@description('Región de Azure donde se crea el NAT Gateway.')
param location string

@description('Tags que se aplican al NAT Gateway.')
param tags object = {}

@description('ID de la IP pública Standard que usará el NAT Gateway para salir a Internet.')
param publicIpId string

@description('Zonas de disponibilidad. Ej: [\'1\'] (debe coincidir con la zona de la IP pública). Vacío = sin zona.')
param zones string[] = []

@description('Minutos de inactividad antes de cerrar una conexión TCP (4-120).')
@minValue(4)
@maxValue(120)
param idleTimeoutInMinutes int = 4

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource natGateway 'Microsoft.Network/natGateways@2024-05-01' = {
  name: name
  location: location
  tags: tags
  zones: zones
  sku: {
    name: 'Standard'
  }
  properties: {
    idleTimeoutInMinutes: idleTimeoutInMinutes
    publicIpAddresses: [
      { id: publicIpId }
    ]
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID del NAT Gateway (se pasa a la subnet en natGatewayId).')
output id string = natGateway.id

@description('Nombre del NAT Gateway.')
output name string = natGateway.name
