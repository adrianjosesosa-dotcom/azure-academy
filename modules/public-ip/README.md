# 📍 Módulo `public-ip`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea una **IP pública estática** SKU Standard, opcionalmente fijada a una zona de disponibilidad.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| IP pública | `Microsoft.Network/publicIPAddresses` | 2024-05-01 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre de la IP pública |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags |
| `zones` | string[] | ❌ | `[]` | Zonas. Ej: `['1']`. Vacío = regional |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID de la IP (se pasa a la VM en `publicIpId`) |
| `ipAddress` | Dirección IP asignada |

## 🚀 Ejemplo de uso
```bicep
module pip 'modules/public-ip/main.bicep' = {
  name: 'deploy-pip'
  params: {
    name: 'AJS-CO-EU2-PIP-01'
    location: 'eastus2'
    zones: ['1']   // la misma zona que la VM
  }
}
```

## 📝 Notas
- La IP es **estática**: no cambia aunque la VM se apague.
- ⚠️ La zona de la IP debe coincidir con la zona de la VM a la que se asocia.
- 💰 Una IP pública Standard se cobra por hora aunque la VM esté apagada.
- Las zonas de una IP no se pueden cambiar después: hay que recrearla.
