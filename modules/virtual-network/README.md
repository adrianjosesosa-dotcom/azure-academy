# 🌐 Módulo `virtual-network`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea una **Virtual Network (VNet)** con todas sus **subnets**. Las subnets se pasan como una lista. A cada una se le puede:

- asociar un NSG;
- añadir service endpoints;
- **delegar** a un servicio (por ejemplo, App Service para VNet Integration);
- asociar un **NAT Gateway**;
- decidir si tiene salida implícita a Internet.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| VNet | `Microsoft.Network/virtualNetworks` | 2024-05-01 |
| Subnets (en línea) | `Microsoft.Network/virtualNetworks/subnets` | 2024-05-01 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre de la VNet |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `addressPrefix` | string | ✅ | — | Rango de la VNet. Ej: `10.10.0.0/16` |
| `subnets` | `subnetConfig[]` | ✅ | — | Lista de subnets (ver abajo) |

**Campos de cada subnet (`subnetConfig`):**

| Campo | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre. Ej: `AJS-CO-EU2-SNET-03` |
| `addressPrefix` | string | ✅ | — | CIDR dentro de la VNet |
| `nsgId` | string | ❌ | sin NSG | ID del NSG a asociar |
| `serviceEndpoints` | string[] | ❌ | `[]` | Ej: `['Microsoft.Storage']` |
| `defaultOutboundAccess` | bool | ❌ | `true` | `false` = subnet privada sin salida implícita a Internet |
| `delegation` | string | ❌ | sin delegación | Servicio al que se delega. Ej: `Microsoft.Web/serverFarms` (VNet Integration). Una subnet delegada no admite VMs |
| `natGatewayId` | string | ❌ | sin NAT | ID de un NAT Gateway para la salida a Internet |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID de la VNet |
| `name` | Nombre de la VNet |
| `subnetIds` | Objeto `{ nombreSubnet: idSubnet }`. Ej: `vnet.outputs.subnetIds['AJS-CO-EU2-SNET-03']` |

## 🚀 Ejemplo de uso
```bicep
module vnet 'modules/virtual-network/main.bicep' = {
  name: 'deploy-vnet'
  params: {
    name: 'AJS-CO-EU2-VNET-01'
    location: 'eastus2'
    addressPrefix: '10.10.0.0/16'
    subnets: [
      { name: 'AJS-CO-EU2-SNET-01', addressPrefix: '10.10.1.0/24', nsgId: nsgPublic.outputs.id }
      // Subnet delegada para la VNet Integration de una Web App
      {
        name: 'AJS-CO-EU2-SNET-03'
        addressPrefix: '10.10.11.0/24'
        nsgId: nsgApp.outputs.id
        defaultOutboundAccess: false
        delegation: 'Microsoft.Web/serverFarms'
      }
      // Subnet privada de VMs con salida a Internet solo por NAT Gateway
      {
        name: 'AJS-CO-EU2-SNET-04'
        addressPrefix: '10.10.12.0/24'
        nsgId: nsgDb.outputs.id
        defaultOutboundAccess: false
        natGatewayId: natGateway.outputs.id
      }
    ]
  }
}

// Usar el ID de una subnet en otro módulo:
// subnetId: vnet.outputs.subnetIds['AJS-CO-EU2-SNET-03']
```

## 📝 Notas
- 🌍 En Azure las subnets son **regionales**: abarcan todas las zonas de disponibilidad. La zona se elige en la VM o en la IP pública, no en la subnet.
- Las subnets se definen **dentro** de la VNet (no como recursos hijos aparte). Así un redespliegue no intenta borrarlas ni recrearlas.
- ⚠️ Una subnet con recursos conectados no se puede borrar ni encoger. Tampoco se puede **delegar** si ya tiene NICs: por eso `SNET-03` queda solo para la VNet Integration.
- Si se quita `natGatewayId` de una subnet, el redespliegue la **desasocia**, pero el NAT Gateway sigue existiendo (modo incremental). Hay que borrarlo a mano ([docs/memory-game.md §6](../../docs/memory-game.md#6-quitar-el-nat-gateway-para-ahorrar-costos)).
- Azure reserva 5 IPs en cada subnet (en una /24 quedan 251 utilizables).
