# 📁 Módulo `resource-group`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea un **Resource Group**, el contenedor lógico donde viven todos los demás recursos del ambiente. Al borrarlo se borra todo lo que contiene.

## 🏗️ Qué crea
| Recurso | Tipo | API |
|---|---|---|
| Resource Group | `Microsoft.Resources/resourceGroups` | 2024-03-01 |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre del RG. Ej: `AJS-CO-EU2-RG-01` |
| `location` | string | ✅ | — | Región. Ej: `eastus2` |
| `tags` | object | ❌ | `{}` | Tags del RG |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `name` | Nombre del RG |
| `id` | ID completo del RG |

## 🚀 Ejemplo de uso
```bicep
// Desde una plantilla con targetScope = 'subscription'
module rg 'modules/resource-group/main.bicep' = {
  name: 'deploy-rg'
  params: {
    name: 'AJS-CO-EU2-RG-01'
    location: 'eastus2'
    tags: { Owner: 'Adrian Jose Sosa' }
  }
}
```

## 📝 Notas
- ⚠️ El módulo usa `targetScope = 'subscription'`: solo se puede llamar desde una plantilla de suscripción.
- Los módulos que van **dentro** del RG se llaman con `scope: resourceGroup('<nombre>')` y `dependsOn: [rg]`.
