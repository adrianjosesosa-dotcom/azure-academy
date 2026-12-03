// =============================================================================
// Módulo: virtual-network
// Propósito: crear una Virtual Network (VNet) con sus subnets.
// Las subnets se reciben como lista, así el módulo sirve para cualquier diseño.
// Nota: en Azure las subnets son REGIONALES (abarcan todas las zonas).
// =============================================================================

// ---------------------------------------------------------------------------
// Tipo: forma que debe tener cada subnet en el parámetro "subnets"
// ---------------------------------------------------------------------------
@description('Configuración de una subnet.')
type subnetConfig = {
  @description('Nombre de la subnet. Ej: AJS-CO-EU2-SNET-03')
  name: string

  @description('Rango CIDR de la subnet. Debe estar dentro del rango de la VNet. Ej: 10.10.11.0/24')
  addressPrefix: string

  @description('ID del NSG a asociar a la subnet. Vacío = sin NSG.')
  nsgId: string?

  @description('Service endpoints a habilitar. Ej: [\'Microsoft.Storage\']')
  serviceEndpoints: string[]?

  @description('true = las VMs pueden salir a Internet sin IP pública (salida implícita). false = subnet privada.')
  defaultOutboundAccess: bool?

  @description('Servicio al que se delega la subnet. Ej: \'Microsoft.Web/serverFarms\' (VNet Integration de App Service). Vacío = sin delegación.')
  delegation: string?

  @description('ID de un NAT Gateway para la salida a Internet de la subnet. Vacío = sin NAT Gateway.')
  natGatewayId: string?
}

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre de la VNet. Ej: AJS-CO-EU2-VNET-01')
param name string

@description('Región de Azure donde se crea la VNet.')
param location string

@description('Tags que se aplican a la VNet.')
param tags object = {}

@description('Rango de direcciones de la VNet. Ej: 10.10.0.0/16')
param addressPrefix string

@description('Lista de subnets a crear dentro de la VNet.')
param subnets subnetConfig[]

// ---------------------------------------------------------------------------
// Recurso: la VNet con sus subnets definidas "en línea"
// (definirlas en línea evita que un redespliegue intente borrarlas)
// ---------------------------------------------------------------------------
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    addressSpace: {
      addressPrefixes: [addressPrefix]
    }
    // Se recorre la lista de subnets y se construye cada una
    subnets: [
      for subnet in subnets: {
        name: subnet.name
        properties: {
          addressPrefix: subnet.addressPrefix
          // Asocia el NSG solo si se indicó uno
          networkSecurityGroup: empty(subnet.?nsgId ?? '') ? null : { id: subnet.nsgId! }
          // Convierte ['Microsoft.Storage'] en [{ service: 'Microsoft.Storage' }]
          serviceEndpoints: map(subnet.?serviceEndpoints ?? [], svc => { service: svc })
          defaultOutboundAccess: subnet.?defaultOutboundAccess ?? true
          // Delegación (una subnet delegada solo la puede usar ese servicio: no admite VMs)
          delegations: empty(subnet.?delegation ?? '')
            ? []
            : [{ name: 'delegation', properties: { serviceName: subnet.delegation! } }]
          // Salida a Internet controlada por NAT Gateway (solo si se indicó uno)
          natGateway: empty(subnet.?natGatewayId ?? '') ? null : { id: subnet.natGatewayId! }
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID de la VNet.')
output id string = vnet.id

@description('Nombre de la VNet.')
output name string = vnet.name

@description('Objeto { nombreSubnet: idSubnet } para buscar el ID de una subnet por su nombre.')
output subnetIds object = toObject(
  subnets,
  s => s.name,
  s => resourceId('Microsoft.Network/virtualNetworks/subnets', vnet.name, s.name)
)
