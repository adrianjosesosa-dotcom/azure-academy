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
| Discos de datos (opcional) | (creados por la VM) | — | `dataDisks[].name` (Ej: `AJS-CO-EU2-DATADISK-01`) |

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
| `osDiskSizeGb` | int | ❌ | `0` | Tamaño del disco del SO en GB. `0` = el de la imagen (30 GB) |
| `privateIpAddress` | string | ❌ | `''` | IP privada **estática**. Vacío = dinámica |
| `dataDisks` | `dataDiskConfig[]` | ❌ | `[]` | Discos de datos vacíos: `{ name, lun, sizeGb, storageAccountType?, caching?, deleteOption? }`. Por defecto `StandardSSD_LRS`, caché `ReadOnly` y `Detach` (el disco se conserva al borrar la VM) |

## 📤 Outputs
| Nombre | Descripción |
|---|---|
| `id` | ID de la VM |
| `name` | Nombre de la VM |
| `privateIp` | IP privada de la VM |

## 🚀 Ejemplo de uso
Así se usa en el proyecto para la VM de PostgreSQL (`deploy-vm-db` en [main.bicep](../../main.bicep)). Es **privada** (sin IP pública), tiene IP estática y un disco de datos que se conserva:
```bicep
module dbVm 'modules/virtual-machine/main.bicep' = {
  name: 'deploy-vm-db'
  scope: resourceGroup('AJS-CO-EU2-RG-01')
  params: {
    name: 'AJS-CO-EU2-VM-02'
    nicName: 'AJS-CO-EU2-NIC-02'
    osDiskName: 'AJS-CO-EU2-OSDISK-02'
    location: 'eastus2'
    subnetId: vnet.outputs.subnetIds['AJS-CO-EU2-SNET-04']
    privateIpAddress: '10.10.12.10'
    zone: '1'
    vmSize: 'Standard_D2als_v7'     // la serie B no está disponible en la suscripción
    diskControllerType: 'NVMe'      // obligatorio en v6/v7
    sshPublicKey: sshPublicKey
    osDiskType: 'StandardSSD_LRS'
    osDiskSizeGb: 30
    dataDisks: [
      { name: 'AJS-CO-EU2-DATADISK-01', lun: 0, sizeGb: 32 }   // StandardSSD_LRS · ReadOnly · Detach
    ]
  }
}
```

El bastion (`deploy-vm-bastion`) usa el mismo módulo con `publicIpId` y sin `dataDisks`.

## 📝 Notas
- ⚠️ **Disponibilidad de tamaños**: no todos los tamaños existen en todas las suscripciones, regiones o zonas. Comprueba con:
  `az vm list-skus -l eastus2 --zone --size Standard_F -o table`
- ⚠️ Los tamaños **v6/v7** solo admiten disco con controlador **NVMe**; para la serie B o v5 usa `diskControllerType: 'SCSI'`.
- El disco del SO y la NIC se **borran junto con la VM** (`deleteOption: 'Delete'`). Los discos de datos, por defecto, **se conservan** (`Detach`). Borrar el Resource Group los elimina igual.
- Los discos de datos se crean **vacíos**: hay que particionarlos, formatearlos y montarlos dentro de la VM ([docs/memory-game.md §5.7](../../docs/memory-game.md#57-formatear-y-montar-el-disco-de-datos-en-datadisk)). Con controlador NVMe (v6/v7) aparecen en `/dev/disk/azure/data/by-lun/<N>` (p. ej. `/dev/nvme0n2`); con SCSI, en `/dev/disk/azure/scsi1/lun<N>`.
- ⚠️ Antes de elegir un tamaño, revisa las **restricciones de tu suscripción** (`NotAvailableForSubscription`): `az vm list-skus -l eastus2 --zone --size <tamaño> --query "[].restrictions[].reasonCode" -o tsv` debe salir vacío.
- 💡 Para ahorrar, desasigna la VM cuando no la uses: `az vm deallocate -g <rg> -n <vm>`.
