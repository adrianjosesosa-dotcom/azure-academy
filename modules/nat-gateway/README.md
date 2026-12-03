# 🚪 Módulo `nat-gateway`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **NAT Gateway** Standard con una IP pública. Sirve para dar **salida a Internet** a subnets privadas (por ejemplo, para `apt` o `docker pull`). Solo permite tráfico de salida: **no abre ningún puerto hacia las VMs**.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| NAT Gateway | `Microsoft.Network/natGateways` | 2024-05-01 |

La IP pública se crea aparte, con el módulo [`public-ip`](../public-ip/README.md).

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del NAT Gateway |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `publicIpId` | string | ✅ | — | ID de la IP pública Standard |
| `zones` | string[] | ❌ | `[]` | Zonas. Debe coincidir con la de la IP pública |
| `idleTimeoutInMinutes` | int | ❌ | `4` | Inactividad TCP permitida (4-120) |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID del NAT Gateway (se pasa a la subnet en `natGatewayId`) |
| `name` | Nombre del NAT Gateway |

## 🚀 Ejemplo de uso
```bicep
module nat 'modules/nat-gateway/main.bicep' = {
  name: 'deploy-nat'
  params: {
    name: 'AJS-CO-EU2-NAT-01'
    location: 'eastus2'
    publicIpId: natPip.outputs.id
    zones: ['1']
  }
}

// En la VNet:  { name: 'AJS-CO-EU2-SNET-04', ..., natGatewayId: nat.outputs.id }
```

## 📝 Notas
- 💰 El NAT Gateway se cobra **por hora** (≈ 32 USD/mes) más los GB procesados, aunque no haya tráfico. Su IP pública suma ≈ 3,6 USD/mes.
- En este proyecto se controla con el parámetro `enableNatGateway`. Para quitarlo y ahorrar, sigue [docs/memory-game.md](../../docs/memory-game.md) (sección "Quitar el NAT Gateway").
- Una subnet con NAT Gateway sale a Internet siempre con la IP del NAT, aunque tenga `defaultOutboundAccess: false`.
- ⚠️ La zona del NAT Gateway y la de su IP pública deben coincidir.
