# Azure Academy: infraestructura con Bicep, App Service y PostgreSQL privado

Plantilla **Bicep** modular que despliega, a nivel de **suscripción**, un entorno en Azure (región `eastus2`):

- Un **Resource Group**.
- Una **VNet** con 2 subnets públicas y 2 privadas. `SNET-03` está delegada a App Service (VNet Integration) y `SNET-04` aloja la base de datos.
- Tres **NSG**: subnets públicas (`NSG-01`), subnet de integración (`NSG-02`) y subnet de la BD (`NSG-03`).
- Una **VM bastion** Ubuntu 24.04 con IP pública, a la que solo se entra por SSH desde la IP del administrador. Es la puerta de entrada a las subnets privadas.
- Un **App Service Plan** Linux (B1) con dos **Web Apps** Node.js 22, solo HTTPS:
  - `app-01`: [countdown](web-apps/countdown/).
  - `app-02`: el [juego de memoria](web-apps/memory-game/).

  Ver la 📘 [guía de despliegue de las web-apps](docs/web-apps.md).
- Una **VM privada de PostgreSQL** (sin IP pública, IP fija y disco de datos) donde el juego guarda su Top 10 con TLS por la red privada. Un **NAT Gateway** opcional le da salida a Internet. Ver la 🧠 [guía del juego de memoria](docs/memory-game.md).
- **Monitoreo de bajo costo**: un **Log Analytics Workspace** (30 días, tope de 0.1 GB/día) y **Application Insights** en las Web Apps. Ver la 📈 [guía de monitoreo](docs/monitoring.md).

`main.bicep` no crea recursos por sí mismo: llama a los módulos de [modules/](modules/), uno por tipo de recurso, y toma los valores del ambiente de [environments/](environments/).

---

## 📍 Estado del proyecto

Última revisión: **3 de diciembre de 2026**. Despliegue en Azure: `azcourse-dev`, en estado **Succeeded** desde el **30/11/2026**.

| Fase | Qué incluye | Código | En Azure |
|---|---|---|---|
| 1. Red y acceso | RG, VNet + 4 subnets, NSG-01/02, bastion VM-01 + PIP-01 | ✅ | ✅ Desplegado |
| 2. App Service | Plan B1 + `ajs-co-eu2-app-01` (countdown) | ✅ | ✅ Desplegado |
| 3. Monitoreo | Log Analytics + Application Insights + diagnostic settings | ✅ | ✅ Desplegado |
| 4. Juego de memoria | `ajs-co-eu2-app-02` + VNet Integration (SNET-03) | ✅ Probado en local | ⏳ Pendiente de `deploy.sh` |
| 5. Base de datos | VM-02 (`Standard_D2als_v7`) + DATADISK-01 + NSG-03 + NAT-01/PIP-02 | ✅ | ⏳ Pendiente de `deploy.sh` y de la instalación manual (Docker + PostgreSQL) |

> ⚠️ **Intento de despliegue del 3/12/2026:** falló en la validación previa con `SkuNotAvailable`. La suscripción (*Microsoft Azure Sponsorship*) tiene bloqueada **toda la serie B** en eastus2 (`NotAvailableForSubscription`), y VM-02 usaba `Standard_B2als_v2`. Como falló en el preflight, **Azure no cambió nada**. Se cambió VM-02 a **`Standard_D2als_v7`** (2 vCPU / 4 GiB, NVMe), que no tiene restricciones en la zona 1. Detalles en [docs/memory-game.md §3](docs/memory-game.md#3-tamaño-de-vm-recomendado).

**Hoy hay en Azure** (`az resource list -g AJS-CO-EU2-RG-01`): 11 recursos de la plantilla y la alerta *Failure Anomalies*, que Application Insights crea solo:

- **Red:** `NSG-01`, `NSG-02`, `VNET-01`, `PIP-01` y `NIC-01`.
- **Bastion:** `VM-01` y `OSDISK-01`.
- **App Service:** `ASP-01` y `ajs-co-eu2-app-01`.
- **Monitoreo:** `LAW-01` y `APPI-01`.

**Siguientes pasos para completar el proyecto** (detalle en [docs/memory-game.md §5](docs/memory-game.md#5-paso-a-paso-de-despliegue-completo)):

1. `export MEMORY_GAME_DB_PASSWORD=…`, después `./scripts/whatif.sh` y `./scripts/deploy.sh`. Esto crea los 8 recursos nuevos y modifica la VNet.
2. Preparar VM-02 ([pasos 5.5 a 5.14](docs/memory-game.md#55-conectarse-al-bastion-y-desde-él-a-la-vm-de-bd), con [bloque «todo en uno»](docs/memory-game.md#comandos-de-la-vm-02-todo-en-uno) para copiar y pegar):
   - sistema base;
   - disco de datos en `/datadisk`;
   - Docker + Compose;
   - cliente `psql`;
   - Azure CLI (opcional);
   - certificado TLS, PostgreSQL en Docker e `init.sql`.
3. `export MEMORY_GAME_DB_CA_CERT=…` y `./scripts/deploy.sh` otra vez.
4. `./scripts/deploy-app.sh memory-game`
5. (Opcional) Quitar el NAT Gateway para ahorrar ≈ 36 USD/mes.

### Cómo queda en Azure después del despliegue completo

![Diagrama de arquitectura](docs/architecture.svg)

| Tipo | Cantidad | Recursos |
|---|---|---|
| Máquinas virtuales | **2** | `VM-01` (bastion), `VM-02` (PostgreSQL) |
| Web Apps | **2** | `ajs-co-eu2-app-01` (countdown), `ajs-co-eu2-app-02` (juego) |
| App Service Plan | 1 | `ASP-01` (B1, compartido) |
| Discos administrados | 3 | `OSDISK-01`, `OSDISK-02`, `DATADISK-01` |
| NICs | 2 | `NIC-01` (dinámica + IP pública), `NIC-02` (`10.10.12.10` estática) |
| IPs públicas | 2 | `PIP-01` (bastion), `PIP-02` (NAT) |
| NAT Gateway | 1 | `NAT-01` (opcional) |
| VNet / subnets | 1 / 4 | `VNET-01` / `SNET-01` … `SNET-04` |
| NSGs | 3 | `NSG-01`, `NSG-02`, `NSG-03` |
| Monitoreo | 2 (+1 alerta) | `LAW-01`, `APPI-01` (+ *Failure Anomalies*) |
| **Total** | **19 recursos + 1 alerta** | Todos en `AJS-CO-EU2-RG-01` con el tag `Owner` |

**Costo mensual aproximado** del ambiente completo:

| Concepto | ≈ USD/mes |
|---|---|
| App Service Plan B1 (las dos Web Apps) | 13 |
| VM-01 bastion (`F1als_v7`) + disco + PIP-01 | 35 |
| VM-02 PostgreSQL (`D2als_v7`) + 2 discos SSD | 67 |
| NAT Gateway + PIP-02 (opcional) | 36 |
| Log Analytics + Application Insights | ≈ 0 |
| **Total** | **≈ 151 con NAT · ≈ 115 sin NAT** |

> 💡 Si el costo es un problema, VM-02 puede bajar a `Standard_F1als_v7` (1 vCPU / 2 GiB, ≈ 30 USD/mes, con `PG_SHARED_BUFFERS=512MB`). La serie B, más barata, no está disponible en esta suscripción.

Para gastar menos:

- Desasigna las VMs cuando no las uses (`az vm deallocate`).
- Quita el NAT Gateway ([docs/memory-game.md §6](docs/memory-game.md#6-quitar-el-nat-gateway-para-ahorrar-costos)).

---

### Recursos que se despliegan

| # | Recurso | Nombre | Detalle | Estado |
|---|---|---|---|---|
| 1 | Resource Group | `AJS-CO-EU2-RG-01` | eastus2 | ✅ |
| 2 | Network Security Group | `AJS-CO-EU2-NSG-01` | Subnets públicas: SSH 22 solo desde `ALLOWED_SSH_IP` | ✅ |
| 3 | Network Security Group | `AJS-CO-EU2-NSG-02` | `SNET-03`: SSH 22 solo desde `10.10.1.0/24` (sin VMs: la subnet queda delegada) | ✅ (cambia de subnets) |
| 4 | Virtual Network | `AJS-CO-EU2-VNET-01` | `10.10.0.0/16` con 4 subnets (`SNET-01` … `SNET-04`) | ✅ (`SNET-03` y `SNET-04` cambian) |
| 5 | Public IP | `AJS-CO-EU2-PIP-01` | Standard · Static · zona 1 | ✅ |
| 6 | Network Interface | `AJS-CO-EU2-NIC-01` | En `SNET-01`, IP privada dinámica + `PIP-01` | ✅ |
| 7 | Virtual Machine | `AJS-CO-EU2-VM-01` | Bastion · Ubuntu 24.04 · `Standard_F1als_v7` · zona 1 · solo clave SSH | ✅ |
| 8 | Managed Disk (SO) | `AJS-CO-EU2-OSDISK-01` | `Standard_LRS`, se borra junto con la VM | ✅ |
| 9 | Log Analytics Workspace | `AJS-CO-EU2-LAW-01` | 30 días · tope 0.1 GB/día | ✅ |
| 10 | Application Insights | `AJS-CO-EU2-APPI-01` | Workspace-based (+ alerta automática *Failure Anomalies*) | ✅ |
| 11 | App Service Plan | `AJS-CO-EU2-ASP-01` | Linux · B1 (1 vCPU / 1.75 GB) · 1 instancia | ✅ |
| 12 | Web App | `ajs-co-eu2-app-01` | countdown · `NODE\|22-lts` · solo HTTPS · TLS 1.2 · FTP y credenciales básicas deshabilitados | ✅ |
| 13 | Network Security Group | `AJS-CO-EU2-NSG-03` | `SNET-04`: PostgreSQL 5432 solo desde `SNET-03`, SSH solo desde el bastion, resto de la VNet denegado | ⏳ |
| 14 | Public IP | `AJS-CO-EU2-PIP-02` | IP de salida del NAT Gateway · zona 1 (si `enableNatGateway = true`) | ⏳ |
| 15 | NAT Gateway | `AJS-CO-EU2-NAT-01` | Salida a Internet de `SNET-04` (apt, docker pull). Opcional | ⏳ |
| 16 | Network Interface | `AJS-CO-EU2-NIC-02` | En `SNET-04`, IP privada **estática** `10.10.12.10`, sin IP pública | ⏳ |
| 17 | Virtual Machine | `AJS-CO-EU2-VM-02` | PostgreSQL en Docker · Ubuntu 24.04 · `Standard_D2als_v7` (2 vCPU / 4 GiB, NVMe) · zona 1 · solo clave SSH | ⏳ |
| 18 | Managed Disk (SO) | `AJS-CO-EU2-OSDISK-02` | 30 GB `StandardSSD_LRS`, se borra junto con la VM | ⏳ |
| 19 | Managed Disk (datos) | `AJS-CO-EU2-DATADISK-01` | 32 GB `StandardSSD_LRS`, montado en `/datadisk` (datos de PostgreSQL). **Se conserva** si se borra la VM | ⏳ |
| 20 | Web App | `ajs-co-eu2-app-02` | Juego de memoria · `NODE\|22-lts` · solo HTTPS · VNet Integration en `SNET-03` | ⏳ |

✅ = existe en Azure · ⏳ = definido en Bicep, pendiente de desplegar. Todos llevan el tag `Owner`. El despliegue no crea asignaciones de roles (RBAC), así que basta con el rol **Contributor** sobre la suscripción.

---

## Arquitectura

El diagrama de [arriba](#cómo-queda-en-azure-después-del-despliegue-completo) ([docs/architecture.svg](docs/architecture.svg)) muestra estos flujos:

| # | Flujo |
|---|---|
| 1 | El administrador entra por SSH (TCP 22) a la IP pública `AJS-CO-EU2-PIP-01` del bastion. `NSG-01` solo admite su IP. |
| 2 | Desde el bastion salta por SSH (`ssh -J`) a `VM-02` (`10.10.12.10`). `NSG-03` solo admite SSH desde `10.10.1.0/24`. |
| 3 | Los usuarios abren `https://ajs-co-eu2-app-01.azurewebsites.net` (countdown) y `https://ajs-co-eu2-app-02.azurewebsites.net` (juego). |
| 4 | `app-02` sale por `SNET-03` (VNet Integration) hacia PostgreSQL en `10.10.12.10:5432`, con TLS verificado. |
| 5 | `VM-02` sale a Internet solo por el NAT Gateway (opcional), para `apt` y `docker pull`. |
| 6 | Las Web Apps envían logs al Log Analytics Workspace y telemetría a Application Insights. |

## App Service (Node.js)

La Web App `ajs-co-eu2-app-01` corre en el plan Linux `AJS-CO-EU2-ASP-01`. Se consume **solo por HTTPS** en `https://ajs-co-eu2-app-01.azurewebsites.net`, y el certificado y el balanceo los pone Azure.

Corre en la **red administrada por Azure**, no en la VNet: no usa tus subnets ni tus NSG, y no alcanza las VMs privadas. El código de las aplicaciones está en [web-apps/](web-apps/). La primera es [web-apps/countdown](web-apps/countdown/), una cuenta regresiva para Año Nuevo.

La segunda Web App, `ajs-co-eu2-app-02`, publica [web-apps/memory-game](web-apps/memory-game/) en el mismo plan. A diferencia de countdown, tiene **VNet Integration** en `SNET-03`: su tráfico hacia IPs privadas entra a la VNet y así llega a PostgreSQL en `AJS-CO-EU2-VM-02`. Ver la 🧠 [guía del juego de memoria](docs/memory-game.md).

![Diagrama de App Service](docs/app-service.svg)

```bash
# Con la infraestructura ya desplegada (paso 4)
./scripts/deploy-app.sh countdown dev      # → ajs-co-eu2-app-01
./scripts/deploy-app.sh memory-game dev    # → ajs-co-eu2-app-02 (requiere la BD: docs/memory-game.md)
```

> 📘 **[Guía de despliegue de las web-apps](docs/web-apps.md)**: cómo funciona App Service, qué red usa, cómo probar en local, cómo desplegar y verificar, cómo agregar apps nuevas, operación, problemas frecuentes y costos.

## Red

![Diagrama de red](docs/network.svg)

### Direccionamiento

| Subnet | CIDR | Zona | NSG | Salida a Internet | Uso |
|---|---|---|---|---|---|
| `AJS-CO-EU2-SNET-01` | `10.10.1.0/24` | 1 | `AJS-CO-EU2-NSG-01` | Sí (vía PIP) | Bastion |
| `AJS-CO-EU2-SNET-02` | `10.10.2.0/24` | 2 | `AJS-CO-EU2-NSG-01` | Sí (default outbound) | Reservada |
| `AJS-CO-EU2-SNET-03` | `10.10.11.0/24` | 1 | `AJS-CO-EU2-NSG-02` | **No** | Delegada a `Microsoft.Web/serverFarms`: VNet Integration de `app-02` (no admite VMs) |
| `AJS-CO-EU2-SNET-04` | `10.10.12.0/24` | 2 | `AJS-CO-EU2-NSG-03` | Solo por `NAT-01` (opcional) | VM de PostgreSQL `10.10.12.10` |

VNet `AJS-CO-EU2-VNET-01`: `10.10.0.0/16`. En cada `/24` hay 251 IPs utilizables, porque Azure reserva 5.

### Reglas NSG (entrada)

| NSG | Prioridad | Regla | Origen | Puerto | Acción |
|---|---|---|---|---|---|
| `AJS-CO-EU2-NSG-01` | 100 | Allow-SSH-From-Admin | `ALLOWED_SSH_IP` | TCP 22 | Allow |
| `AJS-CO-EU2-NSG-02` | 100 | Allow-SSH-From-Bastion-Subnet | `10.10.1.0/24` | TCP 22 | Allow |
| `AJS-CO-EU2-NSG-03` | 100 | Allow-Postgres-From-AppIntegration | `10.10.11.0/24` | TCP 5432 → `10.10.12.10` | Allow |
| `AJS-CO-EU2-NSG-03` | 110 | Allow-SSH-From-Bastion-Subnet | `10.10.1.0/24` | TCP 22 → `10.10.12.10` | Allow |
| `AJS-CO-EU2-NSG-03` | 4000 | Deny-All-VNet-Inbound | VirtualNetwork | * | **Deny** |
| todos | 65000 / 65001 / 65500 | Reglas por defecto de Azure | VirtualNetwork / AzureLB / * | * | Allow / Allow / Deny |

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
| Web App del juego | `ajs-co-eu2-app-02` (parámetro `memoryGameAppName`) |
| NSG de la BD | `AJS-CO-EU2-NSG-03` |
| VM / NIC / discos de la BD | `AJS-CO-EU2-VM-02` / `AJS-CO-EU2-NIC-02` / `AJS-CO-EU2-OSDISK-02` + `AJS-CO-EU2-DATADISK-01` |
| NAT Gateway / su IP | `AJS-CO-EU2-NAT-01` / `AJS-CO-EU2-PIP-02` |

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
│   ├── nat-gateway/              # NAT Gateway (salida a Internet de subnets privadas)
│   ├── virtual-machine/          # VM + NIC (+ disco del SO y discos de datos)
│   ├── log-analytics-workspace/  # Log Analytics Workspace (logs centralizados)
│   ├── application-insights/     # Application Insights workspace-based
│   ├── app-service-plan/         # App Service Plan Linux
│   └── web-app/                  # Web App Node.js (solo HTTPS)
├── web-apps/                     # Código de las aplicaciones (una carpeta por app)
│   ├── countdown/                # Cuenta regresiva para Año Nuevo (Node 22, sin dependencias)
│   └── memory-game/              # Juego de memoria (Node 22 + Express) y archivos de PostgreSQL (db/)
├── scripts/
│   ├── validate.sh               # build + lint + az deployment sub validate
│   ├── whatif.sh                 # simulación (no crea nada)
│   ├── deploy.sh                 # ⚠️ despliegue real (solo personas)
│   ├── deploy-app.sh             # ⚠️ publica una app de web-apps/ en SU Web App (solo personas)
│   ├── generate-traffic.sh       # genera tráfico HTTP para ver datos en App Insights / LAW
│   └── destroy.sh                # ⚠️ borra el RG (solo personas)
└── docs/
    ├── architecture.svg
    ├── network.svg
    ├── app-service.svg           # Diagrama de despliegue y consumo de App Service
    ├── web-apps.md               # 📘 Guía de despliegue de las web-apps
    ├── monitoring.md             # 📈 Guía de monitoreo (LAW + App Insights)
    ├── memory-game.md            # 🧠 Guía del juego de memoria + PostgreSQL en VM privada
    └── memory-game.svg           # Diagrama del juego, la VNet Integration y la BD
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

Para el juego de memoria también hace falta la contraseña del rol `memory_app` de PostgreSQL. Guárdala en un gestor de contraseñas: la usarás otra vez al crear la base de datos.

```bash
export MEMORY_GAME_DB_PASSWORD="$(openssl rand -base64 24 | tr -d '/+=')"
# Después de configurar la VM (ver docs/memory-game.md):
# export MEMORY_GAME_DB_CA_CERT="$(base64 -w0 server.crt)"
```

Las variables solo duran en la terminal donde las defines. Si abres otra, repite el `export`.

### 3. Validar y simular (no crean nada)

```bash
./scripts/validate.sh dev     # compila, pasa el linter y valida contra Azure
./scripts/whatif.sh dev       # muestra qué se crearía, cambiaría o borraría
```

La leyenda del what-if es `+` crear, `~` modificar, `-` borrar y `=` sin cambios. Todos los recursos deben llevar el tag `Owner`.

| Escenario | Qué debe mostrar el what-if |
|---|---|
| Despliegue desde cero | `+` para los 19 recursos de la [tabla de recursos](#recursos-que-se-despliegan) (las subnets aparecen dentro de la VNet) |
| Desde el estado actual (fases 1-3 ya desplegadas) | `+` para los 8 recursos ⏳. `~` en la VNet: `SNET-03` recibe la delegación y `SNET-04` pasa a `NSG-03` y al NAT. countdown sin cambios de configuración |

### 4. Desplegar

```bash
./scripts/deploy.sh dev
```

El script:

1. Muestra el ambiente, el archivo de parámetros y la suscripción de destino.
2. Vuelve a mostrar el what-if y pregunta **`Are you sure you want to execute the deployment? (y/n)`**. Responde `y` para continuar o `n` para cancelar sin crear nada.
3. Al terminar (unos 5 a 8 minutos) imprime los outputs. Entre ellos: la IP del bastion, los comandos SSH (`bastionSshCommand`, `dbSshCommand`), las URLs de las Web Apps (`webApps`) y la IP del NAT.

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

Las VMs de `SNET-04` no tienen IP pública (`SNET-03` está delegada a App Service y no admite VMs). Se llega a ellas usando el bastion como salto, sin copiar tu clave privada al bastion:

```bash
ssh -J azureuser@<ip-publica-bastion> azureuser@10.10.12.10
# o directamente el output del despliegue:
$(az deployment sub show --name azcourse-dev --query properties.outputs.dbSshCommand.value -o tsv)
```

### 6. Desplegar las apps Node.js (opcional)

```bash
./scripts/deploy-app.sh countdown dev       # cuenta regresiva → ajs-co-eu2-app-01
./scripts/deploy-app.sh memory-game dev     # juego de memoria → ajs-co-eu2-app-02
```

El script toma del output `webApps` la Web App que le corresponde a cada app. Empaqueta `web-apps/<app>` en un zip, pide confirmación y lo publica. Detalles, verificación y problemas frecuentes: 📘 **[guía de despliegue de las web-apps](docs/web-apps.md)**.

El juego necesita antes su base de datos: instalar Docker y PostgreSQL en `AJS-CO-EU2-VM-02` y crear la BD. Todo el paso a paso está en 🧠 **[docs/memory-game.md](docs/memory-game.md)**.

### 7. Eliminar el ambiente

```bash
./scripts/destroy.sh dev
```

El script busca el Resource Group en los outputs del despliegue `azcourse-dev`, lista los recursos que contiene y pide escribir **`AJS-CO-EU2-RG-01`** para confirmar. Es **irreversible**: borra las dos VMs y todos sus discos, incluido `DATADISK-01` con la base de datos del juego. También borra toda la red, el NAT, el App Service Plan, las dos Web Apps y el monitoreo. Si quieres conservar el Top 10, haz antes un `pg_dump` ([docs/memory-game.md §7](docs/memory-game.md#respaldos-con-pg_dump)).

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
| Resource Group | `deploy-nsg-public`, `deploy-nsg-app`, `deploy-nsg-db`, `deploy-pip-nat`, `deploy-nat`, `deploy-vnet`, `deploy-pip-bastion`, `deploy-vm-bastion`, `deploy-vm-db`, `deploy-law`, `deploy-appi`, `deploy-asp`, `deploy-webapp`, `deploy-webapp-memory-game` | `az deployment group ... -g $RG` |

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
for d in deploy-pip-bastion deploy-vm-bastion deploy-vm-db deploy-vnet deploy-asp deploy-webapp deploy-webapp-memory-game; do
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
for d in deploy-pip-bastion deploy-vm-bastion deploy-vm-db deploy-vnet deploy-asp deploy-webapp deploy-webapp-memory-game; do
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

# IPs públicas (bastion y NAT)
az network public-ip list -g "$RG" --query "[].{nombre:name, ip:ipAddress, zonas:join(',', zones || \`[]\`)}" -o table

# Web Apps: estado, hostname y VNet Integration
az webapp list -g "$RG" --query "[].{app:name, estado:state, host:defaultHostName, vnet:virtualNetworkSubnetId}" -o table

# NAT Gateway y la subnet a la que está asociado
az network nat gateway list -g "$RG" --query "[].{nat:name, subnets:join(',', subnets[].id)}" -o table

# Discos (SO y datos) y a qué VM están conectados
az disk list -g "$RG" --query "[].{disco:name, gb:diskSizeGB, sku:sku.name, vm:managedBy}" -o table
```

---

## Solución de problemas

| Error | Causa | Solución |
|---|---|---|
| `AADSTS50078` (MFA expirado) | La sesión de Azure CLI caducó | `az login` |
| `Define ALLOWED_SSH_IP` | Falta la variable de entorno | `export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"` |
| `InvalidTemplateDeployment` → `SkuNotAvailable` | El tamaño de VM está **restringido para la suscripción** (`NotAvailableForSubscription`, como la serie B en esta suscripción Sponsorship) o no hay capacidad en esa zona. Falla en la validación previa, así que no se crea nada | Ver las restricciones: `az vm list-skus -l eastus2 --zone --size Standard_D2 --query "[].{n:name, r:restrictions[].reasonCode}" -o table`. Cambia `vmSize` (bastion) o `dbVmSize` + `dbDiskControllerType` (VM-02) en [dev.bicepparam](environments/dev.bicepparam) por uno sin restricciones (v7 → `NVMe`) |
| Outputs vacíos | El despliegue no terminó en `Succeeded` | Revisa las [operaciones fallidas](#ver-el-detalle-de-un-despliegue) y usa los outputs de los módulos ([ver arriba](#listar-outputs-con-yaml)) |
| `Unknown function: items()` | `items()` no existe en JMESPath | Usa `-o yaml` o `jq` con `to_entries` |
| `ssh: connect to host ... port 22: Connection timed out` | Tu IP ya no coincide con la regla de `NSG-01`, o tu red bloquea el puerto 22 | Comprueba tu IP y [actualiza la regla](#requisitos-para-conectarte); prueba sin VPN |
| `Permission denied (publickey)` | La clave privada no corresponde a la pública desplegada, o el usuario no es `azureuser` | Conéctate desde el WSL que tiene `~/.ssh/id_ed25519` o usa `ssh -i <ruta-clave> azureuser@<ip>` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Se volvió a crear la VM con la misma IP | `ssh-keygen -R <ip-bastion>` (o `ssh-keygen -R 10.10.12.10`) y vuelve a conectar |
| `Define MEMORY_GAME_DB_PASSWORD` | Falta la contraseña del rol `memory_app` | `export MEMORY_GAME_DB_PASSWORD="$(openssl rand -base64 24 \| tr -d '/+=')"` (guárdala: se usa también en `init.sql`) |
| Problemas del juego o de PostgreSQL | — | Ver [docs/memory-game.md §8](docs/memory-game.md#8-solución-de-problemas) |

---

## Outputs

| Output | Descripción |
|---|---|
| `resourceGroupName` / `resourceGroupId` | Resource Group creado |
| `vnetId`, `subnetIds` | IDs de la VNet y de cada subnet (por nombre) |
| `bastionPublicIp`, `bastionSshCommand` | IP pública y comando `ssh azureuser@<ip>` |
| `logAnalyticsWorkspaceName`, `appInsightsName` | Nombres del workspace y de Application Insights ([guía de monitoreo](docs/monitoring.md)) |
| `appServicePlanName`, `webAppName` | Nombres del plan y de la Web App de countdown |
| `webAppUrl` | `https://ajs-co-eu2-app-01.azurewebsites.net` ([cómo desplegar la app](docs/web-apps.md#7-desplegar-paso-a-paso)) |
| `webAppDeployCommand` | `./scripts/deploy-app.sh countdown` |
| `webApps` | Mapa app → Web App: `{ countdown: { name, url }, 'memory-game': { name, url } }`. Lo usa `deploy-app.sh` |
| `memoryGameUrl` | `https://ajs-co-eu2-app-02.azurewebsites.net` |
| `dbPrivateIp`, `dbSshCommand` | `10.10.12.10` y `ssh -J azureuser@<bastion> azureuser@10.10.12.10` |
| `natGatewayPublicIp` | IP de salida del NAT Gateway (vacío si `enableNatGateway = false`) |

## Notas

- Las VMs no tienen identidad administrada ni permisos sobre otros servicios de Azure. VM-01 solo es punto de entrada por SSH y VM-02 solo aloja PostgreSQL.
- Para ahorrar, desasigna las VMs cuando no las uses:
  ```bash
  az vm deallocate -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-VM-01
  az vm deallocate -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-VM-02   # el juego se queda sin Top 10 mientras tanto
  ```
  La IP pública del bastion y la privada de VM-02 son estáticas: no cambian al volver a encenderlas.
- Los nombres ya no llevan el ambiente. Para un segundo ambiente, copia `environments/dev.bicepparam` con otros rangos de red y usa otra región o ajusta los números de instancia en `names` y `subnetNames` de [main.bicep](main.bicep); si no, los nombres se repiten.
