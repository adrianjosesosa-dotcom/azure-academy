// =============================================================================
// Módulo: virtual-machine
// Propósito: crear una VM Linux (Ubuntu 24.04 LTS) con su tarjeta de red (NIC).
// - Autenticación solo por clave SSH (sin contraseña).
// =============================================================================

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
          privateIPAllocationMethod: 'Dynamic' // Azure asigna la IP privada de la subnet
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
        managedDisk: {
          storageAccountType: osDiskType
        }
      }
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
