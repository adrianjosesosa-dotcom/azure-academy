// =============================================================================
// Módulo: virtual-machine
// Propósito: crear una VM Linux (Ubuntu 24.04 LTS) con su tarjeta de red (NIC).
// - Autenticación solo por clave SSH (sin contraseña).
// - Opcional: IP privada estática, tamaño del disco del SO y discos de datos.
// =============================================================================

// ---------------------------------------------------------------------------
// Tipo: forma de cada disco de datos en el parámetro "dataDisks"
// ---------------------------------------------------------------------------
@description('Configuración de un disco de datos administrado (se crea vacío).')
type dataDiskConfig = {
  @description('Nombre del disco. Ej: AJS-CO-EU2-DATADISK-01')
  name: string

  @description('LUN (posición del disco en la VM). Ej: 0')
  lun: int

  @description('Tamaño en GB. Ej: 32')
  sizeGb: int

  @description('Tipo de disco: Standard_LRS, StandardSSD_LRS o Premium_LRS (por defecto StandardSSD_LRS).')
  storageAccountType: ('Standard_LRS' | 'StandardSSD_LRS' | 'Premium_LRS')?

  @description('Caché del host: None, ReadOnly o ReadWrite (por defecto ReadOnly).')
  caching: ('None' | 'ReadOnly' | 'ReadWrite')?

  @description('Qué pasa con el disco al borrar la VM: Detach (se conserva) o Delete (por defecto Detach).')
  deleteOption: ('Detach' | 'Delete')?
}

// ---------------------------------------------------------------------------
// Parámetros
// ---------------------------------------------------------------------------
@description('Nombre de la VM. Ej: AJS-CO-EU2-VM-01')
param name string

@description('Nombre de la NIC. Ej: AJS-CO-EU2-NIC-01')
param nicName string

@description('Nombre del disco del SO. Ej: AJS-CO-EU2-OSDISK-01')
param osDiskName string

@description('Región de Azure donde se crea la VM.')
param location string

@description('Tags que se aplican a la VM, la NIC y el disco.')
param tags object = {}

@description('ID de la subnet donde se conecta la NIC.')
param subnetId string

@description('ID de una IP pública para asociar a la NIC. Vacío = VM sin IP pública.')
param publicIpId string = ''

@description('Zona de disponibilidad. Ej: \'1\'. Vacío = sin zona.')
param zone string = ''

@description('Tamaño de la VM. Ej: Standard_F1als_v7 (1 vCPU, 2 GiB RAM).')
param vmSize string = 'Standard_F1als_v7'

@description('Controlador de disco. Los tamaños nuevos (v6/v7) solo admiten NVMe; los antiguos (B, v5) usan SCSI.')
@allowed(['NVMe', 'SCSI'])
param diskControllerType string = 'NVMe'

@description('Usuario administrador para entrar por SSH.')
param adminUsername string = 'azureuser'

@description('Contenido de la clave pública SSH (ej: "ssh-ed25519 AAAA... usuario@equipo").')
param sshPublicKey string

@description('Tipo de disco del SO: Standard_LRS (HDD, más barato), StandardSSD_LRS o Premium_LRS.')
param osDiskType string = 'Standard_LRS'

@description('Tamaño del disco del SO en GB. 0 = el de la imagen (30 GB en Ubuntu).')
param osDiskSizeGb int = 0

@description('IP privada estática dentro de la subnet. Vacío = IP dinámica asignada por Azure.')
param privateIpAddress string = ''

@description('Discos de datos administrados a crear y conectar a la VM. Lista vacía = sin discos de datos.')
param dataDisks dataDiskConfig[] = []

// ---------------------------------------------------------------------------
// Recurso 1: NIC (tarjeta de red) conectada a la subnet
// ---------------------------------------------------------------------------
resource nic 'Microsoft.Network/networkInterfaces@2024-05-01' = {
  name: nicName
  location: location
  tags: tags
  properties: {
    ipConfigurations: [
      {
        name: 'ipconfig1'
        properties: {
          subnet: { id: subnetId }
          // Dinámica: Azure asigna la IP. Estática: siempre la misma (útil para servidores de BD)
          privateIPAllocationMethod: empty(privateIpAddress) ? 'Dynamic' : 'Static'
          privateIPAddress: empty(privateIpAddress) ? null : privateIpAddress
          // Solo se asocia la IP pública si se pasó una
          publicIPAddress: empty(publicIpId) ? null : { id: publicIpId }
        }
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// Recurso 2: la máquina virtual
// ---------------------------------------------------------------------------
resource vm 'Microsoft.Compute/virtualMachines@2024-07-01' = {
  name: name
  location: location
  tags: tags
  zones: empty(zone) ? [] : [zone]
  properties: {
    hardwareProfile: {
      vmSize: vmSize
    }
    // Imagen oficial de Ubuntu 24.04 LTS publicada por Canonical
    storageProfile: {
      diskControllerType: diskControllerType
      imageReference: {
        publisher: 'Canonical'
        offer: 'ubuntu-24_04-lts'
        sku: 'server'
        version: 'latest'
      }
      osDisk: {
        name: osDiskName
        createOption: 'FromImage'
        deleteOption: 'Delete' // el disco se borra junto con la VM
        diskSizeGB: osDiskSizeGb > 0 ? osDiskSizeGb : null
        managedDisk: {
          storageAccountType: osDiskType
        }
      }
      // Discos de datos vacíos: se formatean y montan dentro de la VM (ver docs/memory-game.md)
      dataDisks: [
        for disk in dataDisks: {
          name: disk.name
          lun: disk.lun
          createOption: 'Empty'
          diskSizeGB: disk.sizeGb
          caching: disk.?caching ?? 'ReadOnly'
          deleteOption: disk.?deleteOption ?? 'Detach'
          managedDisk: {
            storageAccountType: disk.?storageAccountType ?? 'StandardSSD_LRS'
          }
        }
      ]
    }
    osProfile: {
      computerName: name
      adminUsername: adminUsername
      linuxConfiguration: {
        disablePasswordAuthentication: true // solo clave SSH
        ssh: {
          publicKeys: [
            {
              path: '/home/${adminUsername}/.ssh/authorized_keys'
              keyData: sshPublicKey
            }
          ]
        }
      }
    }
    networkProfile: {
      networkInterfaces: [
        {
          id: nic.id
          properties: { deleteOption: 'Delete' } // la NIC se borra junto con la VM
        }
      ]
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs
// ---------------------------------------------------------------------------
@description('ID de la VM.')
output id string = vm.id

@description('Nombre de la VM.')
output name string = vm.name

@description('IP privada de la VM dentro de la subnet.')
output privateIp string = nic.properties.ipConfigurations[0].properties.privateIPAddress
