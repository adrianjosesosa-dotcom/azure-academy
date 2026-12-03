// =============================================================================
// main.bicep — Orquestador del proyecto
// -----------------------------------------------------------------------------
// Crea, en este orden:
//   1. Resource Group
//   2. NSG público (bastion), NSG privado (apps) y NSG de la base de datos
//   3. NAT Gateway + su IP pública (opcional, salida a Internet de la subnet de BD)
//   4. VNet con 2 subnets públicas y 2 subnets privadas de apps
//      (SNET-03 delegada a App Service para VNet Integration; SNET-04 para la BD)
//   5. IP pública del bastion
//   6. VM bastion (Ubuntu) en la subnet pública 01, zona 1 (con su NIC y disco)
//   7. VM de PostgreSQL (Ubuntu, sin IP pública) en SNET-04, con disco de datos
//   8. Log Analytics Workspace (logs centralizados, retención 30 días, tope 0.1 GB/día)
//   9. Application Insights (workspace-based, guarda sus datos en el LAW)
//  10. App Service Plan Linux (B1), con sus métricas enviadas al LAW
//  11. Web App countdown (Node.js, solo HTTPS, sin integración con la VNet)
//  12. Web App memory-game (Node.js, solo HTTPS, con VNet Integration en SNET-03
//      para llegar a PostgreSQL por la red privada)
//  Las Web Apps usan App Insights (agente sin código) y envían sus logs al LAW.
//  Guía del juego y la BD: docs/memory-game.md
//
// No se crea ningún recurso directamente aquí: todo se hace llamando a los
// módulos de la carpeta ./modules (un módulo por tipo de recurso).
// Los valores de cada ambiente están en ./environments/<ambiente>.bicepparam
//
// Convención de nombres: <INICIALES>-<PAÍS>-<REGIÓN>-<TIPO>-<NN>
//   Ej: AJS-CO-EU2-RG-01   (todo en MAYÚSCULAS)
//   Recursos con restricciones de nombre (p. ej. Storage): sin guiones y en minúsculas.
// Tags: solo "Owner".
// =============================================================================

// El despliegue es a nivel de suscripción porque crea el Resource Group.
targetScope = 'subscription'

// ---------------------------------------------------------------------------
// Parámetros generales
// ---------------------------------------------------------------------------
@description('Iniciales de nombre y apellido (3-4 letras). Primer segmento de los nombres. Ej: AJS')
@minLength(3)
@maxLength(4)
param ownerInitials string

@description('Código de país ISO 3166 (2 letras) donde se encuentra el responsable. Ej: CO')
@minLength(2)
@maxLength(2)
param countryCode string

@description('Región de Azure donde se crean todos los recursos (debe existir en locationCodes).')
@allowed(['eastus', 'eastus2', 'centralus', 'westus', 'westus2', 'westus3', 'southcentralus', 'northcentralus', 'brazilsouth', 'canadacentral'])
param location string = 'eastus2'

// ---------------------------------------------------------------------------
// Parámetros de tags
// ---------------------------------------------------------------------------
@description('Tag "Owner": persona o equipo responsable.')
param owner string

// ---------------------------------------------------------------------------
// Parámetros de red
// ---------------------------------------------------------------------------
@description('Rango de la VNet.')
param vnetAddressPrefix string = '10.10.0.0/16'

@description('Rango de la subnet pública 01 (zona 1, aquí vive el bastion).')
param publicSubnet01Prefix string = '10.10.1.0/24'

@description('Rango de la subnet pública 02 (zona 2, reservada para crecer).')
param publicSubnet02Prefix string = '10.10.2.0/24'

@description('Rango de la subnet privada de apps 01 (zona 1).')
param appSubnet01Prefix string = '10.10.11.0/24'

@description('Rango de la subnet privada de apps 02 (zona 2).')
param appSubnet02Prefix string = '10.10.12.0/24'

@description('IP o rango público (CIDR) desde el que se permite SSH al bastion. Ej: 203.0.113.10/32')
@minLength(7) // evita desplegar con la variable ALLOWED_SSH_IP vacía
param allowedSshSourceIp string

// ---------------------------------------------------------------------------
// Parámetros del bastion
// ---------------------------------------------------------------------------
@description('Tamaño de la VM bastion. Debe estar disponible en la región y zona elegidas.')
param vmSize string = 'Standard_F1als_v7'

@description('Controlador de disco del bastion: NVMe para tamaños v6/v7, SCSI para B o v5.')
@allowed(['NVMe', 'SCSI'])
param diskControllerType string = 'NVMe'

@description('Zona de disponibilidad del bastion (y de su IP pública).')
param bastionZone string = '1'

@description('Usuario administrador del bastion.')
param adminUsername string = 'azureuser'

@description('Clave pública SSH para entrar al bastion.')
@minLength(20) // evita desplegar con la variable SSH_PUBLIC_KEY vacía
param sshPublicKey string

// ---------------------------------------------------------------------------
// Parámetros de App Service
// ---------------------------------------------------------------------------
@description('SKU del App Service Plan Linux. B1 = Basic, 1 vCPU / 1.75 GB.')
@allowed(['F1', 'B1', 'B2', 'B3', 'P0v3', 'P1v3'])
param appServicePlanSku string = 'B1'

@description('Runtime de la Web App. Ver: az webapp list-runtimes --os linux')
param nodeRuntime string = 'NODE|22-lts'

@description('Nombre de la Web App (DNS global). Vacío = nombre por convención en minúsculas.')
param webAppName string = ''

// ---------------------------------------------------------------------------
// Parámetros del juego de memoria y su base de datos (ver docs/memory-game.md)
// ---------------------------------------------------------------------------
@description('Nombre de la Web App del juego (DNS global). Vacío = nombre por convención (…-app-02).')
param memoryGameAppName string = ''

@description('Tamaño de la VM de PostgreSQL. Recomendado: Standard_D2als_v7 (2 vCPU / 4 GiB). La serie B no está disponible en la suscripción.')
param dbVmSize string = 'Standard_D2als_v7'

@description('Controlador de disco de la VM de BD: NVMe para v6/v7 (obligatorio); SCSI para la serie B o v5.')
@allowed(['NVMe', 'SCSI'])
param dbDiskControllerType string = 'NVMe'

@description('Zona de disponibilidad de la VM de BD (y del NAT Gateway y su IP).')
param dbZone string = '1'

@description('IP privada estática de la VM de BD. Debe estar dentro de appSubnet02Prefix.')
param dbPrivateIp string = '10.10.12.10'

@description('Tamaño del disco de datos donde vive PostgreSQL (GB).')
@minValue(4)
@maxValue(1024)
param dbDataDiskSizeGb int = 32

@description('true = crea el NAT Gateway y lo asocia a SNET-04 (salida a Internet de la VM de BD).')
param enableNatGateway bool = true

@description('Contraseña del rol memory_app de PostgreSQL (la usa la Web App del juego).')
@secure()
param memoryGameDbPassword string = ''

@description('Certificado TLS público del servidor PostgreSQL en base64 (base64 -w0 server.crt). Vacío = TLS sin verificar.')
param memoryGameDbCaCert string = ''

// ---------------------------------------------------------------------------
// Parámetros de monitoreo
// ---------------------------------------------------------------------------
@description('Días de retención del Log Analytics Workspace (30 = mínimo, sin costo de retención).')
@minValue(30)
@maxValue(730)
param logRetentionInDays int = 30

@description('Tope de ingesta diaria del workspace en GB (string, p. ej. "0.1"). "-1" = sin tope.')
param logDailyQuotaGb string = '0.1'

// ---------------------------------------------------------------------------
// Variables: nombres y tags calculados a partir de los parámetros
// ---------------------------------------------------------------------------

// Código de 3 letras de cada región (tercer segmento del nombre)
var locationCodes = {
  eastus: 'EUS'
  eastus2: 'EU2'
  centralus: 'CUS'
  westus: 'WUS'
  westus2: 'WU2'
  westus3: 'WU3'
  southcentralus: 'SCU'
  northcentralus: 'NCU'
  brazilsouth: 'BRS'
  canadacentral: 'CAC'
}

// Prefijo común: <INICIALES>-<PAÍS>-<REGIÓN>  → Ej: AJS-CO-EU2
var namePrefix = toUpper('${ownerInitials}-${countryCode}-${locationCodes[location]}')

// Convención de nombres: <PREFIJO>-<TIPO>-<NN>
var names = {
  resourceGroup: '${namePrefix}-RG-01'
  vnet: '${namePrefix}-VNET-01'
  nsgPublic: '${namePrefix}-NSG-01'
  nsgApp: '${namePrefix}-NSG-02'
  bastionPip: '${namePrefix}-PIP-01'
  bastionVm: '${namePrefix}-VM-01'
  bastionNic: '${namePrefix}-NIC-01'
  bastionOsDisk: '${namePrefix}-OSDISK-01'
  logAnalytics: '${namePrefix}-LAW-01'
  appInsights: '${namePrefix}-APPI-01'
  appServicePlan: '${namePrefix}-ASP-01'
  // La Web App forma un hostname global (<nombre>.azurewebsites.net): va en minúsculas
  webApp: empty(webAppName) ? toLower('${namePrefix}-APP-01') : webAppName
  memoryGameApp: empty(memoryGameAppName) ? toLower('${namePrefix}-APP-02') : memoryGameAppName
  // Base de datos del juego (PostgreSQL en VM privada)
  nsgDb: '${namePrefix}-NSG-03'
  dbVm: '${namePrefix}-VM-02'
  dbNic: '${namePrefix}-NIC-02'
  dbOsDisk: '${namePrefix}-OSDISK-02'
  dbDataDisk: '${namePrefix}-DATADISK-01'
  natGateway: '${namePrefix}-NAT-01'
  natPip: '${namePrefix}-PIP-02'
}

// Nombres de subnets (se reutilizan en varios lugares)
var subnetNames = {
  public01: '${namePrefix}-SNET-01'
  public02: '${namePrefix}-SNET-02'
  app01: '${namePrefix}-SNET-03'
  app02: '${namePrefix}-SNET-04'
}

// Tag común aplicado a TODOS los recursos
var tags = {
  Owner: owner
}

// ---------------------------------------------------------------------------
// 1. Resource Group
// ---------------------------------------------------------------------------
module rg 'modules/resource-group/main.bicep' = {
  name: 'deploy-rg'
  params: {
    name: names.resourceGroup
    location: location
    tags: tags
  }
}

// ---------------------------------------------------------------------------
// 2. NSGs
// ---------------------------------------------------------------------------

// NSG público: solo permite SSH al bastion desde la IP del administrador
module nsgPublic 'modules/network-security-group/main.bicep' = {
  name: 'deploy-nsg-public'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg] // el RG debe existir antes
  params: {
    name: names.nsgPublic
    location: location
    tags: tags
    securityRules: [
      {
        name: 'Allow-SSH-From-Admin'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: allowedSshSourceIp
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
    ]
  }
}

// NSG privado: SSH solo desde la subnet del bastion.
// El resto del tráfico interno de la VNet lo permite la regla por defecto AllowVnetInBound,
// y el tráfico entrante desde Internet lo bloquea la regla por defecto DenyAllInBound.
module nsgApp 'modules/network-security-group/main.bicep' = {
  name: 'deploy-nsg-app'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.nsgApp
    location: location
    tags: tags
    securityRules: [
      {
        name: 'Allow-SSH-From-Bastion-Subnet'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: publicSubnet01Prefix
          sourcePortRange: '*'
          destinationAddressPrefix: '*'
          destinationPortRange: '22'
        }
      }
    ]
  }
}

// NSG de la base de datos (SNET-04): PostgreSQL solo desde la subnet de
// integración de la Web App, SSH solo desde el bastion, y el resto del tráfico
// interno de la VNet BLOQUEADO (anula la regla por defecto AllowVnetInBound).
module nsgDb 'modules/network-security-group/main.bicep' = {
  name: 'deploy-nsg-db'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.nsgDb
    location: location
    tags: tags
    securityRules: [
      {
        name: 'Allow-Postgres-From-AppIntegration'
        properties: {
          priority: 100
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: appSubnet01Prefix // SNET-03: salida de la Web App del juego
          sourcePortRange: '*'
          destinationAddressPrefix: dbPrivateIp
          destinationPortRange: '5432'
        }
      }
      {
        name: 'Allow-SSH-From-Bastion-Subnet'
        properties: {
          priority: 110
          direction: 'Inbound'
          access: 'Allow'
          protocol: 'Tcp'
          sourceAddressPrefix: publicSubnet01Prefix
          sourcePortRange: '*'
          destinationAddressPrefix: dbPrivateIp
          destinationPortRange: '22'
        }
      }
      {
        name: 'Deny-All-VNet-Inbound'
        properties: {
          priority: 4000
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

// ---------------------------------------------------------------------------
// 3. NAT Gateway (opcional): salida a Internet de SNET-04 para apt / docker pull.
//    Para quitarlo y ahorrar: enableNatGateway = false (ver docs/memory-game.md).
// ---------------------------------------------------------------------------
module natPip 'modules/public-ip/main.bicep' = if (enableNatGateway) {
  name: 'deploy-pip-nat'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.natPip
    location: location
    tags: tags
    zones: [dbZone]
  }
}

module natGateway 'modules/nat-gateway/main.bicep' = if (enableNatGateway) {
  name: 'deploy-nat'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.natGateway
    location: location
    tags: tags
    publicIpId: natPip!.outputs.id
    zones: [dbZone]
  }
}

// ---------------------------------------------------------------------------
// 4. VNet + subnets
// ---------------------------------------------------------------------------
module vnet 'modules/virtual-network/main.bicep' = {
  name: 'deploy-vnet'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.vnet
    location: location
    tags: tags
    addressPrefix: vnetAddressPrefix
    subnets: [
      // --- Subnets públicas (pueden tener recursos con IP pública) ---
      {
        name: subnetNames.public01
        addressPrefix: publicSubnet01Prefix
        nsgId: nsgPublic.outputs.id
      }
      {
        name: subnetNames.public02
        addressPrefix: publicSubnet02Prefix
        nsgId: nsgPublic.outputs.id
      }
      // --- Subnets privadas de apps (sin salida implícita a Internet) ---
      // SNET-03: delegada a App Service → VNet Integration de la Web App del juego (no admite VMs)
      {
        name: subnetNames.app01
        addressPrefix: appSubnet01Prefix
        nsgId: nsgApp.outputs.id
        defaultOutboundAccess: false
        delegation: 'Microsoft.Web/serverFarms'
      }
      // SNET-04: VM de PostgreSQL. Salida a Internet solo por el NAT Gateway (si está activo)
      {
        name: subnetNames.app02
        addressPrefix: appSubnet02Prefix
        nsgId: nsgDb.outputs.id
        defaultOutboundAccess: false
        natGatewayId: enableNatGateway ? natGateway!.outputs.id : ''
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// 5. IP pública del bastion (misma zona que la VM)
// ---------------------------------------------------------------------------
module bastionPip 'modules/public-ip/main.bicep' = {
  name: 'deploy-pip-bastion'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.bastionPip
    location: location
    tags: tags
    zones: [bastionZone]
  }
}

// ---------------------------------------------------------------------------
// 6. VM bastion en la subnet pública 01
// ---------------------------------------------------------------------------
module bastionVm 'modules/virtual-machine/main.bicep' = {
  name: 'deploy-vm-bastion'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.bastionVm
    nicName: names.bastionNic
    osDiskName: names.bastionOsDisk
    location: location
    tags: tags
    subnetId: vnet.outputs.subnetIds[subnetNames.public01]
    publicIpId: bastionPip.outputs.id
    zone: bastionZone
    vmSize: vmSize
    diskControllerType: diskControllerType
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
  }
}

// ---------------------------------------------------------------------------
// 7. VM de PostgreSQL en SNET-04 (privada, sin IP pública, IP estática)
//    Docker y PostgreSQL se instalan a mano: docs/memory-game.md
//    El disco de datos se monta en /datadisk y guarda la base de datos.
// ---------------------------------------------------------------------------
module dbVm 'modules/virtual-machine/main.bicep' = {
  name: 'deploy-vm-db'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.dbVm
    nicName: names.dbNic
    osDiskName: names.dbOsDisk
    location: location
    tags: tags
    subnetId: vnet.outputs.subnetIds[subnetNames.app02]
    privateIpAddress: dbPrivateIp
    zone: dbZone
    vmSize: dbVmSize
    diskControllerType: dbDiskControllerType
    adminUsername: adminUsername
    sshPublicKey: sshPublicKey
    osDiskType: 'StandardSSD_LRS'
    osDiskSizeGb: 30
    dataDisks: [
      {
        name: names.dbDataDisk
        lun: 0
        sizeGb: dbDataDiskSizeGb
        storageAccountType: 'StandardSSD_LRS'
        caching: 'ReadOnly'
        deleteOption: 'Detach' // si se borra la VM, el disco con la BD se conserva
      }
    ]
  }
}

// ---------------------------------------------------------------------------
// 8. Log Analytics Workspace (destino central de logs y telemetría)
// ---------------------------------------------------------------------------
module logAnalytics 'modules/log-analytics-workspace/main.bicep' = {
  name: 'deploy-law'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.logAnalytics
    location: location
    tags: tags
    retentionInDays: logRetentionInDays
    dailyQuotaGb: logDailyQuotaGb
  }
}

// ---------------------------------------------------------------------------
// 9. Application Insights (workspace-based)
// ---------------------------------------------------------------------------
module appInsights 'modules/application-insights/main.bicep' = {
  name: 'deploy-appi'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.appInsights
    location: location
    tags: tags
    workspaceId: logAnalytics.outputs.id
  }
}

// ---------------------------------------------------------------------------
// 10. App Service Plan Linux (corre en la red administrada por Azure, no en la VNet)
// ---------------------------------------------------------------------------
module appServicePlan 'modules/app-service-plan/main.bicep' = {
  name: 'deploy-asp'
  scope: resourceGroup(names.resourceGroup)
  dependsOn: [rg]
  params: {
    name: names.appServicePlan
    location: location
    tags: tags
    skuName: appServicePlanSku
    logAnalyticsWorkspaceId: logAnalytics.outputs.id
  }
}

// ---------------------------------------------------------------------------
// 11. Web App countdown, Node.js (solo HTTPS en https://<nombre>.azurewebsites.net)
// ---------------------------------------------------------------------------
module webApp 'modules/web-app/main.bicep' = {
  name: 'deploy-webapp'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.webApp
    location: location
    tags: tags
    appServicePlanId: appServicePlan.outputs.id
    linuxFxVersion: nodeRuntime
    logAnalyticsWorkspaceId: logAnalytics.outputs.id
    appSettings: {
      NODE_ENV: 'production'
      // Application Insights con agente sin código (no requiere cambios en server.js)
      APPLICATIONINSIGHTS_CONNECTION_STRING: appInsights.outputs.connectionString
      ApplicationInsightsAgent_EXTENSION_VERSION: '~3'
      XDT_MicrosoftApplicationInsights_Mode: 'default'
    }
  }
}

// ---------------------------------------------------------------------------
// 12. Web App memory-game, Node.js, con VNet Integration en SNET-03.
//     Llega a PostgreSQL (dbPrivateIp:5432) por la red privada, con TLS.
//     La contraseña va en secureAppSettings: no queda en el historial de despliegues.
// ---------------------------------------------------------------------------
module memoryGameApp 'modules/web-app/main.bicep' = {
  name: 'deploy-webapp-memory-game'
  scope: resourceGroup(names.resourceGroup)
  params: {
    name: names.memoryGameApp
    location: location
    tags: tags
    appServicePlanId: appServicePlan.outputs.id
    linuxFxVersion: nodeRuntime
    logAnalyticsWorkspaceId: logAnalytics.outputs.id
    vnetSubnetId: vnet.outputs.subnetIds[subnetNames.app01]
    appSettings: {
      NODE_ENV: 'production'
      APPLICATIONINSIGHTS_CONNECTION_STRING: appInsights.outputs.connectionString
      ApplicationInsightsAgent_EXTENSION_VERSION: '~3'
      XDT_MicrosoftApplicationInsights_Mode: 'default'
      // Conexión a PostgreSQL (rol con mínimo privilegio: solo SELECT e INSERT)
      PGHOST: dbPrivateIp
      PGPORT: '5432'
      PGDATABASE: 'memory_game'
      PGUSER: 'memory_app'
      PG_CA_CERT_B64: memoryGameDbCaCert
    }
    secureAppSettings: {
      PGPASSWORD: memoryGameDbPassword
    }
  }
}

// ---------------------------------------------------------------------------
// Outputs: lo que necesitas después del despliegue
// ---------------------------------------------------------------------------
@description('Nombre del Resource Group.')
output resourceGroupName string = rg.outputs.name

@description('ID del Resource Group.')
output resourceGroupId string = rg.outputs.id

@description('ID de la VNet.')
output vnetId string = vnet.outputs.id

@description('IDs de las subnets, por nombre.')
output subnetIds object = vnet.outputs.subnetIds

@description('IP pública del bastion.')
output bastionPublicIp string = bastionPip.outputs.ipAddress

@description('Comando para entrar al bastion por SSH.')
output bastionSshCommand string = 'ssh ${adminUsername}@${bastionPip.outputs.ipAddress}'

@description('Nombre del Log Analytics Workspace.')
output logAnalyticsWorkspaceName string = logAnalytics.outputs.name

@description('Nombre de Application Insights.')
output appInsightsName string = appInsights.outputs.name

@description('Nombre del App Service Plan.')
output appServicePlanName string = appServicePlan.outputs.name

@description('Nombre de la Web App.')
output webAppName string = webApp.outputs.name

@description('URL HTTPS de la Web App.')
output webAppUrl string = webApp.outputs.url

@description('Comando para desplegar la app countdown (ver docs/web-apps.md).')
output webAppDeployCommand string = './scripts/deploy-app.sh countdown'

@description('Web Apps por nombre de carpeta en web-apps/ (lo usa scripts/deploy-app.sh).')
output webApps object = {
  countdown: {
    name: webApp.outputs.name
    url: webApp.outputs.url
  }
  'memory-game': {
    name: memoryGameApp.outputs.name
    url: memoryGameApp.outputs.url
  }
}

@description('URL HTTPS del juego de memoria.')
output memoryGameUrl string = memoryGameApp.outputs.url

@description('IP privada de la VM de PostgreSQL.')
output dbPrivateIp string = dbVm.outputs.privateIp

@description('Comando para entrar a la VM de PostgreSQL pasando por el bastion.')
output dbSshCommand string = 'ssh -J ${adminUsername}@${bastionPip.outputs.ipAddress} ${adminUsername}@${dbVm.outputs.privateIp}'

@description('IP pública de salida del NAT Gateway (vacío si enableNatGateway = false).')
output natGatewayPublicIp string = enableNatGateway ? natPip!.outputs.ipAddress : ''
