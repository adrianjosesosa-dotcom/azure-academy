// =============================================================================
// Módulo: public-ip
// Propósito: crear una IP pública estática SKU Standard.
// Se puede fijar a una zona de disponibilidad (debe coincidir con la de la VM).
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre de la IP pública. Ej: AJS-CO-EU2-PIP-01')
param name string

@description('Región de Azure donde se crea la IP pública.')
param location string

@description('Tags que se aplican a la IP pública.')
param tags object = {}

@description('Zonas de disponibilidad. Ej: [\'1\']. Lista vacía = sin zona (regional).')
param zones string[] = []

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource publicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
  name: name
  location: location
  tags: tags
  zones: zones
  sku: {
    name: 'Standard' // Standard es obligatorio para IPs zonales; Basic está retirado
    tier: 'Regional'
  }
  properties: {
    publicIPAllocationMethod: 'Static' // la IP no cambia aunque la VM se apague
    publicIPAddressVersion: 'IPv4'
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID de la IP pública (se asocia a la NIC de la VM).')
output id string = publicIp.id

@description('Dirección IP asignada.')
output ipAddress string = publicIp.properties.ipAddress
