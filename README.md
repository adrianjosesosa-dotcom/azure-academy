# Azure Academy: infraestructura base con Bicep

Plantilla **Bicep** modular que despliega, a nivel de **suscripción**, un entorno base en Azure (región `eastus2`):

- Un **Resource Group**.
- Una **VNet** con 2 subnets públicas y 2 subnets privadas de aplicaciones, repartidas en 2 zonas de disponibilidad.
- Dos **NSG**: uno para las subnets públicas y otro para las privadas.
- Una **VM bastion** Ubuntu 24.04 con IP pública, a la que solo se entra por SSH desde la IP del administrador. Es la puerta de entrada a las subnets privadas.
- Un **App Service Plan** Linux (B1) y una **Web App** Node.js 22, accesible solo por HTTPS, donde se publican las apps de [web-apps/](web-apps/). Ver la 📘 [guía de despliegue de las web-apps](docs/web-apps.md).
- **Monitoreo de bajo costo**: un **Log Analytics Workspace** (30 días, tope de 0.1 GB/día) que recibe los logs de la Web App y las métricas del plan, y **Application Insights** en la Web App. Ver la 📈 [guía de monitoreo](docs/monitoring.md).

`main.bicep` no crea recursos por sí mismo: llama a los módulos de [modules/](modules/), uno por tipo de recurso, y toma los valores del ambiente de [environments/](environments/).

### Recursos que se despliegan

| # | Recurso | Nombre | Detalle |
|---|---|---|---|
| 1 | Resource Group | `AJS-CO-EU2-RG-01` | eastus2 |
| 2 | Network Security Group | `AJS-CO-EU2-NSG-01` | Subnets públicas: SSH 22 solo desde `ALLOWED_SSH_IP` |
| 3 | Network Security Group | `AJS-CO-EU2-NSG-02` | Subnets de apps: SSH 22 solo desde `10.10.1.0/24` |
| 4 | Virtual Network | `AJS-CO-EU2-VNET-01` | `10.10.0.0/16` con 4 subnets (`SNET-01` … `SNET-04`) |
| 5 | Public IP | `AJS-CO-EU2-PIP-01` | Standard · Static · zona 1 |
| 6 | Network Interface | `AJS-CO-EU2-NIC-01` | En `SNET-01`, IP privada dinámica + `PIP-01` |
| 7 | Virtual Machine | `AJS-CO-EU2-VM-01` | Ubuntu 24.04 · `Standard_F1als_v7` · zona 1 · solo clave SSH |
| 8 | Managed Disk (SO) | `AJS-CO-EU2-OSDISK-01` | `Standard_LRS`, se borra junto con la VM |
| 9 | App Service Plan | `AJS-CO-EU2-ASP-01` | Linux · B1 (1 vCPU / 1.75 GB) · 1 instancia |
| 10 | Web App | `ajs-co-eu2-app-01` | `NODE\|22-lts` · solo HTTPS · TLS 1.2 · FTP y credenciales básicas deshabilitados |

Todos llevan el tag `Owner`. El despliegue no crea asignaciones de roles (RBAC), así que basta con el rol **Contributor** sobre la suscripción.

---

## Arquitectura

![Diagrama de arquitectura](docs/architecture.svg)

| # | Flujo |
|---|---|
| 1 | El administrador entra por SSH (TCP 22) a la IP pública `AJS-CO-EU2-PIP-01` del bastion. `NSG-01` solo admite su IP. |
| 2 | Desde el bastion salta por SSH a las VMs de las subnets de apps. `NSG-02` solo admite SSH desde `10.10.1.0/24`. |

## App Service (Node.js)

La Web App `ajs-co-eu2-app-01` corre en el plan Linux `AJS-CO-EU2-ASP-01`. Se consume **solo por HTTPS** en `https://ajs-co-eu2-app-01.azurewebsites.net`, y el certificado y el balanceo los pone Azure.

Corre en la **red administrada por Azure**, no en la VNet: no usa tus subnets ni tus NSG, y no alcanza las VMs privadas. El código de las aplicaciones está en [web-apps/](web-apps/). La primera es [web-apps/countdown](web-apps/countdown/), una cuenta regresiva para Año Nuevo.

![Diagrama de App Service](docs/app-service.svg)

```bash
# Con la infraestructura ya desplegada (paso 4)
./scripts/deploy-app.sh countdown dev
```

> 📘 **[Guía de despliegue de las web-apps](docs/web-apps.md)**: cómo funciona App Service, qué red usa, cómo probar en local, cómo desplegar y verificar, cómo agregar apps nuevas, operación, problemas frecuentes y costos.

## Red

![Diagrama de red](docs/network.svg)

### Direccionamiento

| Subnet | CIDR | Zona | NSG | Salida a Internet | Uso |
|---|---|---|---|---|---|
| `AJS-CO-EU2-SNET-01` | `10.10.1.0/24` | 1 | `AJS-CO-EU2-NSG-01` | Sí (vía PIP) | Bastion |
| `AJS-CO-EU2-SNET-02` | `10.10.2.0/24` | 2 | `AJS-CO-EU2-NSG-01` | Sí (default outbound) | Reservada |
| `AJS-CO-EU2-SNET-03` | `10.10.11.0/24` | 1 | `AJS-CO-EU2-NSG-02` | **No** | Apps |
| `AJS-CO-EU2-SNET-04` | `10.10.12.0/24` | 2 | `AJS-CO-EU2-NSG-02` | **No** | Apps |

VNet `AJS-CO-EU2-VNET-01`: `10.10.0.0/16`. En cada `/24` hay 251 IPs utilizables, porque Azure reserva 5.

### Reglas NSG (entrada)

| NSG | Prioridad | Regla | Origen | Puerto | Acción |
|---|---|---|---|---|---|
| `AJS-CO-EU2-NSG-01` | 100 | Allow-SSH-From-Admin | `ALLOWED_SSH_IP` | TCP 22 | Allow |
| `AJS-CO-EU2-NSG-02` | 100 | Allow-SSH-From-Bastion-Subnet | `10.10.1.0/24` | TCP 22 | Allow |
| ambos | 65000 / 65001 / 65500 | Reglas por defecto de Azure | VirtualNetwork / AzureLB / * | * | Allow / Allow / Deny |

---

## Convención de nombres

Formato: **`<INICIALES>-<PAÍS>-<REGIÓN>-<TIPO>-<NN>`**

| Segmento | Valor | Significado |
|---|---|---|
| `AJS` | `ownerInitials` | Iniciales de nombre y apellido (3-4 letras) |
| `CO` | `countryCode` | País del responsable (ISO 3166) |
| `EU2` | derivado de `location` | Región de 3 letras (`eastus2` → `EU2`, `centralus` → `CUS`…) |
| `RG`, `VNET`… | fijo | Tipo de recurso |
| `01` | fijo | Número de instancia (2 dígitos) |

- Los nombres van en **MAYÚSCULAS**.
- Si en el futuro se agrega un recurso con restricciones de nombre (por ejemplo, una Storage Account), va **sin guiones y en minúsculas**: `ajscoeu2st01`.

| Recurso | Nombre |
|---|---|
| Resource Group | `AJS-CO-EU2-RG-01` |
| Virtual Network | `AJS-CO-EU2-VNET-01` |
| Subnets | `AJS-CO-EU2-SNET-01` … `AJS-CO-EU2-SNET-04` |
| NSG público / privado | `AJS-CO-EU2-NSG-01` / `AJS-CO-EU2-NSG-02` |
| IP pública bastion | `AJS-CO-EU2-PIP-01` |
| VM bastion | `AJS-CO-EU2-VM-01` |
| NIC bastion | `AJS-CO-EU2-NIC-01` |
| Disco del SO | `AJS-CO-EU2-OSDISK-01` |
| App Service Plan | `AJS-CO-EU2-ASP-01` |
| Web App | `ajs-co-eu2-app-01`. Va en **minúsculas** porque forma el hostname global `<nombre>.azurewebsites.net`. Se puede cambiar con el parámetro `webAppName` |

Los nombres internos de los deployments de los módulos (`deploy-*`) no siguen la convención porque no son recursos.

Para agregar una región, añádela al objeto `locationCodes` y a `@allowed` de `location` en [main.bicep](main.bicep).

## Tags

Todos los recursos llevan **un solo tag**:

| Tag | Parámetro | Valor (dev) |
|---|---|---|
| `Owner` | `owner` | El definido en [dev.bicepparam](environments/dev.bicepparam) |

---

## Estructura

```
.
├── main.bicep                    # Orquestador (targetScope = subscription)
├── environments/
│   └── dev.bicepparam            # Valores del ambiente (iniciales, país, región, Owner, red, VM)
├── modules/                      # Un módulo por tipo de recurso (cada uno con su README)
│   ├── resource-group/
│   ├── network-security-group/
│   ├── virtual-network/
│   ├── public-ip/
│   ├── virtual-machine/          # VM + NIC (+ disco del SO)
│   ├── log-analytics-workspace/  # Log Analytics Workspace (logs centralizados)
│   ├── application-insights/     # Application Insights workspace-based
│   ├── app-service-plan/         # App Service Plan Linux
│   └── web-app/                  # Web App Node.js (solo HTTPS)
├── web-apps/                     # Código de las aplicaciones (una carpeta por app)
│   └── countdown/                # Cuenta regresiva para Año Nuevo (Node 22, sin dependencias)
├── scripts/
│   ├── validate.sh               # build + lint + az deployment sub validate
│   ├── whatif.sh                 # simulación (no crea nada)
│   ├── deploy.sh                 # ⚠️ despliegue real (solo personas)
│   ├── deploy-app.sh             # ⚠️ publica una app de web-apps/ en la Web App (solo personas)
│   ├── generate-traffic.sh       # genera tráfico HTTP para ver datos en App Insights / LAW
│   └── destroy.sh                # ⚠️ borra el RG (solo personas)
└── docs/
    ├── architecture.svg
    ├── network.svg
    ├── app-service.svg           # Diagrama de despliegue y consumo de App Service
    ├── web-apps.md               # 📘 Guía de despliegue de las web-apps
    └── monitoring.md             # 📈 Guía de monitoreo (LAW + App Insights)
```

## Requisitos

- WSL Ubuntu (o Linux/macOS) con **Azure CLI** ≥ 2.60 y **Bicep CLI** (`az bicep install`).
- Sesión iniciada con `az login`, en la suscripción correcta y con rol **Contributor** (o superior).
- Un par de claves SSH: la pública en `~/.ssh/id_ed25519.pub` o `~/.ssh/id_rsa.pub` (o en la variable `SSH_PUBLIC_KEY`) y su privada en el mismo equipo desde el que te conectarás.
- La variable `ALLOWED_SSH_IP` con tu IP pública en formato CIDR.
- `jq` (opcional, para las consultas): `sudo apt-get install -y jq`.

## Despliegue paso a paso

Todos los comandos se ejecutan en la terminal de **Ubuntu (WSL)**, desde la raíz del proyecto.

> `deploy.sh` crea recursos con **costo** y `destroy.sh` borra el Resource Group completo. Los dos piden confirmación y solo debe ejecutarlos una persona.

### 1. Iniciar sesión y elegir la suscripción

```bash
cd ~/azure/azure-academy

az login
az account show --query "{sub:name, id:id}" -o table
# Si no es la suscripción correcta:
# az account set --subscription "<nombre o id de la suscripción>"
```

Si un comando devuelve `AADSTS50078` es que el MFA caducó: vuelve a ejecutar `az login`.

### 2. Definir las variables de entorno

El archivo `environments/dev.bicepparam` lee dos valores del entorno para no guardarlos en el repositorio:

```bash
export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"   # tu IP pública, la única con SSH al bastion
echo "$ALLOWED_SSH_IP"
```

`SSH_PUBLIC_KEY` es opcional: si no la defines, los scripts usan `~/.ssh/id_ed25519.pub` o `~/.ssh/id_rsa.pub`. Si no tienes clave, créala con `ssh-keygen -t ed25519`.

Las variables solo duran en la terminal donde las defines. Si abres otra, repite el `export`.

### 3. Validar y simular (no crean nada)

```bash
./scripts/validate.sh dev     # compila, pasa el linter y valida contra Azure
./scripts/whatif.sh dev       # muestra qué se crearía, cambiaría o borraría
```

La leyenda del what-if es `+` crear, `~` modificar, `-` borrar y `=` sin cambios. En un despliegue desde cero deben aparecer con `+` los 10 recursos `AJS-CO-EU2-*` de la [tabla de recursos](#recursos-que-se-despliegan) (las subnets aparecen dentro de la VNet), todos con el tag `Owner`.

### 4. Desplegar

```bash
./scripts/deploy.sh dev
```

El script:

1. Muestra el ambiente, el archivo de parámetros y la suscripción de destino.
2. Vuelve a mostrar el what-if y pregunta **`Are you sure you want to execute the deployment? (y/n)`**. Responde `y` para continuar o `n` para cancelar sin crear nada.
3. Al terminar (unos 3 a 5 minutos) imprime los outputs: la IP pública del bastion y el comando SSH.

Si el despliegue termina en `Failed`, consulta [Solución de problemas](#solución-de-problemas).

### 5. Conectarte al bastion

```bash
# Comando SSH listo para usar (output del despliegue)
az deployment sub show --name azcourse-dev --query properties.outputs.bastionSshCommand.value -o tsv

# Conectarte directamente
ssh azureuser@$(az deployment sub show --name azcourse-dev --query properties.outputs.bastionPublicIp.value -o tsv)
```

#### Requisitos para conectarte

| # | Requisito | Cómo comprobarlo |
|---|---|---|
| 1 | **La clave privada** que corresponde a la pública usada al desplegar. Los scripts usan `~/.ssh/id_ed25519.pub`, así que conéctate desde el mismo WSL, que tiene `~/.ssh/id_ed25519`. | `ls -l ~/.ssh/id_ed25519*` |
| 2 | **Tu IP pública actual** debe ser la misma que `ALLOWED_SSH_IP` tenía al desplegar. Si cambias de red, VPN o tu proveedor te cambia la IP, `NSG-01` te bloquea. | `curl -s https://api.ipify.org` y compárala con la regla del NSG (ver abajo) |
| 3 | **Tu red debe permitir salida por TCP 22.** Algunas redes corporativas o VPN la bloquean. | `nc -vz <ip-bastion> 22` (si se queda colgado, prueba en otra red o sin VPN) |
| 4 | **Usuario `azureuser`** (parámetro `adminUsername`). | — |
| 5 | **La VM encendida.** | `az vm list -g AJS-CO-EU2-RG-01 -d --query "[].powerState" -o tsv` → `VM running` |

Para ver qué IP admite el NSG:

```bash
az network nsg rule show -g AJS-CO-EU2-RG-01 --nsg-name AJS-CO-EU2-NSG-01 -n Allow-SSH-From-Admin --query sourceAddressPrefix -o tsv
```

Si tu IP cambió, actualiza la regla. Hay dos formas:

```bash
# Opción A: volver a desplegar con la IP nueva (recomendado: la plantilla sigue siendo la fuente de verdad)
export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"
./scripts/deploy.sh dev

# Opción B: cambio rápido solo en la regla (el próximo deploy.sh la sobrescribe con ALLOWED_SSH_IP)
az network nsg rule update -g AJS-CO-EU2-RG-01 --nsg-name AJS-CO-EU2-NSG-01 -n Allow-SSH-From-Admin \
  --source-address-prefixes "$(curl -s https://api.ipify.org)/32"
```

#### Saltar a las VMs de las subnets de apps

Las VMs de `SNET-03` y `SNET-04` no tienen IP pública. Se llega a ellas usando el bastion como salto, sin copiar tu clave privada al bastion:

```bash
ssh -J azureuser@<ip-publica-bastion> azureuser@<ip-privada-vm-app>
```

### 6. Desplegar la app Node.js (opcional)

```bash
./scripts/deploy-app.sh countdown dev
```

Empaqueta `web-apps/countdown` en un zip, pide confirmación y lo publica en la Web App. Después, la app se abre en el output `webAppUrl`. Detalles, verificación y problemas frecuentes: 📘 **[guía de despliegue de las web-apps](docs/web-apps.md)**.

### 7. Eliminar el ambiente

```bash
./scripts/destroy.sh dev
```

El script busca el Resource Group en los outputs del despliegue `azcourse-dev`, lista los recursos que contiene y pide escribir **`AJS-CO-EU2-RG-01`** para confirmar. Es **irreversible**: borra la VM, su disco, toda la red, el App Service Plan y la Web App.

Si `azcourse-dev` está en `Failed`, el despliegue no tiene outputs y el script responde `❌ No se encontró el despliegue`. En ese caso, revisa primero el contenido del RG y bórralo a mano:

```bash
az resource list -g AJS-CO-EU2-RG-01 --query "[].{tipo:type, nombre:name}" -o table
az group delete --name AJS-CO-EU2-RG-01          # pide confirmación (y/n)
az deployment sub delete --name azcourse-dev
```

---

## Consultar despliegues, outputs y recursos

Los comandos de esta sección **solo leen**: no crean ni modifican nada. Para no repetir nombres, define antes estas variables:

```bash
RG=AJS-CO-EU2-RG-01
DEPLOYMENT=azcourse-dev
```

### Los dos niveles de despliegue

`deploy.sh` crea **un despliegue a nivel de suscripción** (`azcourse-dev`, que corresponde a `main.bicep`). Ese despliegue, a su vez, crea **un despliegue por módulo**:

| Nivel | Nombre | Dónde se consulta |
|---|---|---|
| Suscripción | `azcourse-dev`, `deploy-rg` | `az deployment sub ...` |
| Resource Group | `deploy-vnet`, `deploy-nsg-public`, `deploy-nsg-app`, `deploy-pip-bastion`, `deploy-vm-bastion`, `deploy-asp`, `deploy-webapp` | `az deployment group ... -g $RG` |

Si el despliegue principal falla, los módulos que sí terminaron conservan **sus propios outputs**.

### Listar despliegues

```bash
# Suscripción
az deployment sub list \
  --query "[].{nombre:name, estado:properties.provisioningState, fecha:properties.timestamp}" -o table

# Resource Group (uno por módulo)
az deployment group list -g "$RG" \
  --query "[].{nombre:name, estado:properties.provisioningState, fecha:properties.timestamp}" -o table
```

### Ver el detalle de un despliegue

```bash
# Estado, duración y código de error
az deployment sub show --name "$DEPLOYMENT" \
  --query "{estado:properties.provisioningState, duracion:properties.duration, error:properties.error.details[0].code}" -o yaml

# Parámetros con los que se ejecutó
az deployment sub show --name "$DEPLOYMENT" --query properties.parameters -o yaml

# Operaciones: qué módulo terminó bien y cuál falló
az deployment operation sub list --name "$DEPLOYMENT" \
  --query "[].{recurso:properties.targetResource.resourceName, estado:properties.provisioningState}" -o table

# Solo el mensaje de las operaciones fallidas
az deployment operation sub list --name "$DEPLOYMENT" \
  --query "[?properties.provisioningState=='Failed'].properties.statusMessage.error.message" -o tsv

# Operaciones dentro de un módulo
az deployment operation group list -g "$RG" --name deploy-vm-bastion \
  --query "[].{recurso:properties.targetResource.resourceName, estado:properties.provisioningState}" -o table
```

### Listar outputs con YAML

No necesita herramientas extra:

```bash
# Despliegue principal (vacío si no terminó en Succeeded)
az deployment sub show --name "$DEPLOYMENT" --query properties.outputs -o yaml

# Outputs de cada módulo
for d in deploy-pip-bastion deploy-vm-bastion deploy-vnet deploy-asp deploy-webapp; do
  echo "== $d"
  az deployment group show -g "$RG" -n "$d" --query properties.outputs -o yaml
done

# Un valor suelto, sin comillas (útil en scripts)
az deployment sub show --name "$DEPLOYMENT" --query properties.outputs.bastionPublicIp.value -o tsv
az deployment group show -g "$RG" -n deploy-pip-bastion --query properties.outputs.ipAddress.value -o tsv
```

### Listar outputs con jq

Imprime los outputs como una tabla de dos columnas, nombre y valor:

```bash
# Despliegue principal
az deployment sub show --name "$DEPLOYMENT" --query properties.outputs -o json \
  | jq -r 'to_entries[] | "\(.key)\t\(.value.value | tostring)"' | column -t -s $'\t'

# Outputs de cada módulo
for d in deploy-pip-bastion deploy-vm-bastion deploy-vnet deploy-asp deploy-webapp; do
  echo "== $d"
  az deployment group show -g "$RG" -n "$d" --query properties.outputs -o json \
    | jq -r 'to_entries[] | "\(.key)\t\(.value.value | tostring)"' | column -t -s $'\t'
done

# Un valor suelto
az deployment sub show --name "$DEPLOYMENT" --query properties.outputs -o json | jq -r '.bastionPublicIp.value'

# Un output de tipo objeto: los IDs de las subnets
az deployment sub show --name "$DEPLOYMENT" --query properties.outputs -o json \
  | jq -r '.subnetIds.value | to_entries[] | "\(.key)\t\(.value)"' | column -t -s $'\t'
```

> En el `--query` de Azure CLI (JMESPath) **no existe** una función `items()` para recorrer clave/valor. Si la usas, verás `Unknown function: items()`. Para listar pares nombre/valor usa `-o yaml` o `jq` con `to_entries`.

### Listar los recursos

```bash
# Todos los recursos del RG, con su tag Owner
az resource list -g "$RG" --query "[].{tipo:type, nombre:name, owner:tags.Owner}" -o table

# Lo mismo con YAML
az resource list -g "$RG" --query "[].{tipo:type, nombre:name, tags:tags}" -o yaml

# Lo mismo con jq
az resource list -g "$RG" -o json \
  | jq -r '.[] | [.type, .name, (.tags.Owner // "-")] | @tsv' | column -t -s $'\t'

# Recursos con tags distintos de "solo Owner" (no debería salir ninguno)
az resource list -g "$RG" -o json | jq -r '.[] | select((.tags // {} | keys) != ["Owner"]) | .name'

# Tags del Resource Group
az group show -n "$RG" --query tags -o yaml
```

Por tipo de recurso:

```bash
# VM: tamaño, IPs y estado
az vm list -g "$RG" -d \
  --query "[].{vm:name, tamano:hardwareProfile.vmSize, ipPublica:publicIps, ipPrivada:privateIps, estado:powerState}" -o table

# Subnets con su CIDR y su NSG (jq para quedarse con el nombre del NSG)
az network vnet subnet list -g "$RG" --vnet-name AJS-CO-EU2-VNET-01 -o json \
  | jq -r '.[] | [.name, .addressPrefix, (.networkSecurityGroup.id | split("/") | last)] | @tsv' | column -t

# Reglas de un NSG
az network nsg rule list -g "$RG" --nsg-name AJS-CO-EU2-NSG-01 \
  --query "[].{regla:name, prio:priority, origen:sourceAddressPrefix, puerto:destinationPortRange, accion:access}" -o table

# IP pública
az network public-ip show -g "$RG" -n AJS-CO-EU2-PIP-01 --query "{ip:ipAddress, sku:sku.name, zonas:zones}" -o yaml
```

---

## Solución de problemas

| Error | Causa | Solución |
|---|---|---|
| `AADSTS50078` (MFA expirado) | La sesión de Azure CLI caducó | `az login` |
| `Define ALLOWED_SSH_IP` | Falta la variable de entorno | `export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"` |
| `SkuNotAvailable` / falta de capacidad | El tamaño de VM no está disponible en la zona | Consulta `az vm list-skus -l eastus2 --zone --size Standard_F -o table` y cambia `vmSize` en [dev.bicepparam](environments/dev.bicepparam) |
| Outputs vacíos | El despliegue no terminó en `Succeeded` | Revisa las [operaciones fallidas](#ver-el-detalle-de-un-despliegue) y usa los outputs de los módulos ([ver arriba](#listar-outputs-con-yaml)) |
| `Unknown function: items()` | `items()` no existe en JMESPath | Usa `-o yaml` o `jq` con `to_entries` |
| `ssh: connect to host ... port 22: Connection timed out` | Tu IP ya no coincide con la regla de `NSG-01`, o tu red bloquea el puerto 22 | Comprueba tu IP y [actualiza la regla](#requisitos-para-conectarte); prueba sin VPN |
| `Permission denied (publickey)` | La clave privada no corresponde a la pública desplegada, o el usuario no es `azureuser` | Conéctate desde el WSL que tiene `~/.ssh/id_ed25519` o usa `ssh -i <ruta-clave> azureuser@<ip>` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Se volvió a crear la VM con la misma IP | `ssh-keygen -R <ip-bastion>` y vuelve a conectar |

---

## Outputs

| Output | Descripción |
|---|---|
| `resourceGroupName` / `resourceGroupId` | Resource Group creado |
| `vnetId`, `subnetIds` | IDs de la VNet y de cada subnet (por nombre) |
| `bastionPublicIp`, `bastionSshCommand` | IP pública y comando `ssh azureuser@<ip>` |
| `logAnalyticsWorkspaceName`, `appInsightsName` | Nombres del workspace y de Application Insights ([guía de monitoreo](docs/monitoring.md)) |
| `appServicePlanName`, `webAppName` | Nombres del plan y de la Web App |
| `webAppUrl` | `https://ajs-co-eu2-app-01.azurewebsites.net` ([cómo desplegar la app](docs/web-apps.md#7-desplegar-paso-a-paso)) |
| `webAppDeployCommand` | `./scripts/deploy-app.sh countdown` |

## Notas

- La VM no tiene identidad administrada ni permisos sobre otros servicios de Azure; solo se usa como punto de entrada por SSH.
- Para ahorrar, desasigna la VM cuando no la uses: `az vm deallocate -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-VM-01`. La IP pública es estática, así que no cambia al volver a encenderla.
- Los nombres ya no llevan el ambiente. Para un segundo ambiente, copia `environments/dev.bicepparam` con otros rangos de red y usa otra región o ajusta los números de instancia en `names` y `subnetNames` de [main.bicep](main.bicep); si no, los nombres se repiten.
