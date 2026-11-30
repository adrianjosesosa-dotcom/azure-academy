# 🖥️ Módulo `virtual-machine`

## 📑 Índice
1. [Qué hace](#-qué-hace)
2. [Qué crea](#️-qué-crea)
3. [Parámetros](#️-parámetros)
4. [Outputs](#-outputs)
5. [Ejemplo de uso](#-ejemplo-de-uso)
6. [Notas](#-notas)

## 📌 Qué hace
Crea una **VM Linux Ubuntu 24.04 LTS** con su tarjeta de red (NIC):
- 🔑 se accede **solo con clave SSH** (sin contraseña);
- 📍 se puede fijar a una zona de disponibilidad y asociar una IP pública (opcional).

## 🏗️ Qué crea
| Recurso | Tipo | API | Nombre |
|---|---|---|---|
| NIC | `Microsoft.Network/networkInterfaces` | 2024-05-01 | `<nicName>` (Ej: `AJS-CO-EU2-NIC-01`) |
| VM | `Microsoft.Compute/virtualMachines` | 2024-07-01 | `<name>` |
| Disco del SO | (creado por la VM) | — | `<osDiskName>` (Ej: `AJS-CO-EU2-OSDISK-01`) |

## ⚙️ Parámetros
| Nombre | Tipo | Obligatorio | Por defecto | Descripción |
|---|---|---|---|---|
| `name` | string | ✅ | — | Nombre de la VM. Ej: `AJS-CO-EU2-VM-01` |
| `nicName` | string | ✅ | — | Nombre de la NIC. Ej: `AJS-CO-EU2-NIC-01` |
| `osDiskName` | string | ✅ | — | Nombre del disco del SO. Ej: `AJS-CO-EU2-OSDISK-01` |
| `location` | string | ✅ | — | Región |
| `tags` | object | ❌ | `{}` | Tags (VM y NIC) |
| `subnetId` | string | ✅ | — | Subnet donde se conecta la NIC |
| `publicIpId` | string | ❌ | `''` | IP pública a asociar. Vacío = sin IP pública |
| `zone` | string | ❌ | `''` | Zona: `'1'`, `'2'`, `'3'`. Vacío = sin zona |
| `vmSize` | string | ❌ | `Standard_F1als_v7` | Tamaño (CPU/RAM) |
| `diskControllerType` | string | ❌ | `NVMe` | `NVMe` (tamaños v6/v7) o `SCSI` (serie B, v5) |
| `adminUsername` | string | ❌ | `azureuser` | Usuario SSH |
| `sshPublicKey` | string | ✅ | — | Clave pública SSH |
| `osDiskType` | string | ❌ | `Standard_LRS` | `Standard_LRS`, `StandardSSD_LRS` o `Premium_LRS` |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID de la VM |
| `name` | Nombre de la VM |
| `privateIp` | IP privada de la VM |

## 🚀 Ejemplo de uso
Ejemplo: una VM de aplicación **privada** (sin IP pública) en la zona 2:
```bicep
module appVm 'modules/virtual-machine/main.bicep' = {
  name: 'deploy-vm-app'
  scope: resourceGroup('AJS-CO-EU2-RG-01')
  params: {
    name: 'AJS-CO-EU2-VM-02'
    nicName: 'AJS-CO-EU2-NIC-02'
    osDiskName: 'AJS-CO-EU2-OSDISK-02'
    location: 'eastus2'
    subnetId: vnet.outputs.subnetIds['AJS-CO-EU2-SNET-04']
    zone: '2'
    sshPublicKey: sshPublicKey
  }
}
```

## 📝 Notas
- ⚠️ **Disponibilidad de tamaños**: no todos los tamaños existen en todas las suscripciones, regiones o zonas. Comprueba con:
  `az vm list-skus -l eastus2 --zone --size Standard_F -o table`
- ⚠️ Los tamaños **v6/v7** solo admiten disco con controlador **NVMe**; para la serie B o v5 usa `diskControllerType: 'SCSI'`.
- El disco del SO y la NIC se **borran junto con la VM** (`deleteOption: 'Delete'`).
- 💡 Para ahorrar, desasigna la VM cuando no la uses: `az vm deallocate -g <rg> -n <vm>`.
