// =============================================================================
// Módulo: network-security-group
// Propósito: crear un NSG (firewall de capa 4) con las reglas que se le pasen.
// Es genérico: el mismo módulo sirve para el NSG público y para el privado.
// Nota: Azure agrega siempre reglas por defecto (prioridad 65000+):
//   - AllowVnetInBound, AllowAzureLoadBalancerInBound, DenyAllInBound
//   - AllowVnetOutBound, AllowInternetOutBound, DenyAllOutBound
// =============================================================================

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre del NSG. Ej: AJS-CO-EU2-NSG-01')
param name string

@description('Región de Azure donde se crea el NSG.')
param location string

@description('Tags que se aplican al NSG.')
param tags object = {}

@description('''Lista de reglas de seguridad. Cada elemento tiene la forma:
{
  name: 'Allow-SSH'
  properties: {
    priority: 100, direction: 'Inbound', access: 'Allow', protocol: 'Tcp'
    sourceAddressPrefix: '1.2.3.4/32', sourcePortRange: '*'
    destinationAddressPrefix: '*', destinationPortRange: '22'
  }
}''')
param securityRules array = []

// ---------------------------------------------------------------------------
// Recurso
// ---------------------------------------------------------------------------
resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: name
  location: location
  tags: tags
  properties: {
    securityRules: securityRules
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID del NSG (se usa para asociarlo a una subnet).')
output id string = nsg.id

@description('Nombre del NSG.')
output name string = nsg.name
