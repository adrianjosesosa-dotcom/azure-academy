# 🛡️ Módulo `network-security-group`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **Network Security Group (NSG)**, un firewall que filtra el tráfico por IP, puerto y protocolo. Es **genérico**: las reglas llegan por parámetro, así que el mismo módulo sirve para los tres NSG del proyecto:

| NSG | Subnets | Uso |
|---|---|---|
| `NSG-01` | SNET-01/02 | Públicas |
| `NSG-02` | SNET-03 | VNet Integration |
| `NSG-03` | SNET-04 | Base de datos |

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| NSG | `Microsoft.Network/networkSecurityGroups` | 2024-05-01 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del NSG |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `securityRules` | array | ❌ | `[]` | Reglas de seguridad (ver ejemplo) |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID del NSG (para asociarlo a una subnet) |
| `name` | Nombre del NSG |

## 🚀 Ejemplo de uso
```bicep
// NSG-03 del proyecto (subnet de la BD): PostgreSQL solo desde la subnet de
// VNet Integration y el resto del tráfico de la VNet denegado
module nsgDb 'modules/network-security-group/main.bicep' = {
  name: 'deploy-nsg-db'
  params: {
    name: 'AJS-CO-EU2-NSG-03'
    location: 'eastus2'
    securityRules: [
      {
        name: 'Allow-Postgres-From-AppIntegration'
        properties: {
          priority: 100               // 100-4096: menor número = mayor prioridad
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: '10.10.11.0/24'
          sourcePortRange: '*'
          destinationAddressPrefix: '10.10.12.10'
          destinationPortRange: '5432'
        }
      }
      // ... Allow-SSH-From-Bastion-Subnet (110) ...
      {
        name: 'Deny-All-VNet-Inbound'
        properties: {
          priority: 4000              // anula AllowVnetInBound (65000)
          direction: 'Inbound'
          access: 'Deny'
          protocol: '*'
          sourceAddressPrefix: 'VirtualNetwork'
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '*'
        }
      }
    ]
  }
}
```

## 📝 Notas
- Azure añade siempre unas **reglas por defecto** (prioridad 65000 o más) que no se pueden borrar:

  | Regla | Dirección | Efecto |
  |---|---|---|
  | `AllowVnetInBound` | Entrada | Permite el tráfico entre recursos de la VNet |
  | `AllowAzureLoadBalancerInBound` | Entrada | Permite las sondas del balanceador |
  | `DenyAllInBound` | Entrada | Bloquea todo lo demás |
  | `AllowVnetOutBound` / `AllowInternetOutBound` | Salida | Permiten la salida |
  | `DenyAllOutBound` | Salida | Bloquea el resto |

- Las prioridades deben ser **únicas** dentro de cada dirección.
