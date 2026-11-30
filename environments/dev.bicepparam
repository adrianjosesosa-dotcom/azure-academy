// =============================================================================
// environments/dev.bicepparam — Valores del ambiente DEV
// -----------------------------------------------------------------------------
// Para crear un ambiente nuevo: copia este archivo (ej: qa.bicepparam) y cambia
// los valores marcados con  👉 CAMBIAR  (ver docs/07-nuevo-ambiente.md).
// =============================================================================

// Indica qué plantilla usa este archivo de parámetros
using '../main.bicep'

// --- Convención de nombres: <INICIALES>-<PAÍS>-<REGIÓN>-<TIPO>-<NN> ---------
// Resultado con estos valores: AJS-CO-EU2-RG-01, AJS-CO-EU2-VNET-01, AJS-CO-EU2-VM-01...
param ownerInitials = 'AJS' //          👉 CAMBIAR: iniciales de nombre y apellido (3-4 letras)
param countryCode = 'CO' //             👉 CAMBIAR: país ISO 3166 (2 letras)
param location = 'eastus2' //           👉 CAMBIAR si quieres otra región (código EU2)

// --- Tags (solo Owner) -------------------------------------------------------
param owner = 'adrianjose.sosa@globant.com' //     👉 CAMBIAR: responsable

// --- Red ---------------------------------------------------------------------
// 👉 CAMBIAR en cada ambiente para que los rangos NO se solapen (ej: qa = 10.20.x.x)
param vnetAddressPrefix = '10.10.0.0/16'
param publicSubnet01Prefix = '10.10.1.0/24'
param publicSubnet02Prefix = '10.10.2.0/24'
param appSubnet01Prefix = '10.10.11.0/24'
param appSubnet02Prefix = '10.10.12.0/24'

// IP pública desde la que se permite SSH. Se lee de una variable de entorno
// para no guardarla en el repositorio. Ej: export ALLOWED_SSH_IP="203.0.113.10/32"
// (si el editor marca BCP427 es solo porque la variable no existe en su sesión; los scripts la definen)
param allowedSshSourceIp = readEnvironmentVariable('ALLOWED_SSH_IP')

// --- Bastion -----------------------------------------------------------------
// Ver tamaños disponibles: az vm list-skus -l eastus2 --zone --size Standard_F -o table
param vmSize = 'Standard_F1als_v7' //   👉 CAMBIAR si necesitas otra capacidad
param diskControllerType = 'NVMe' //    NVMe para v6/v7; SCSI para Standard_B* o v5
param bastionZone = '1'
param adminUsername = 'azureuser'

// Clave pública SSH, también desde variable de entorno.
// Los scripts la toman de ~/.ssh/id_ed25519.pub o ~/.ssh/id_rsa.pub si no está definida.
param sshPublicKey = readEnvironmentVariable('SSH_PUBLIC_KEY')

// --- App Service (ver docs/web-apps.md) --------------------------------------
// Plan Linux + Web App Node.js, solo HTTPS, sin integración con la VNet.
param appServicePlanSku = 'B1' //       👉 CAMBIAR: F1 (gratis, sin Always On), B1, B2, B3, P0v3, P1v3
param nodeRuntime = 'NODE|22-lts' //    👉 CAMBIAR si necesitas otra versión (az webapp list-runtimes --os linux)
// param webAppName = 'mi-nombre-unico' // 👉 descomentar si ajs-co-eu2-app-01 ya está ocupado (DNS global)
