# 🧠 Guía del juego de memoria + PostgreSQL en VM privada

Arquitectura, seguridad y paso a paso para desplegar [web-apps/memory-game](../web-apps/memory-game/). Es un juego de parejas con tres niveles. El **Top 10 de cada nivel** se guarda en **PostgreSQL**, que corre en Docker sobre una **VM sin IP pública**. La Web App llega a esa VM por la red privada de la VNet.

> ← Volver al [README principal](../README.md) · Guía general de App Service: [web-apps.md](web-apps.md)

> 📍 **Estado (3/12/2026):**
> - **Código:** el juego, el Bicep y los archivos de la BD están listos y probados en local (19 pruebas, más una prueba de integración con PostgreSQL 16 y TLS).
> - **Azure:** aún **no** está desplegado. En Azure solo existen las fases 1-3 ([estado del proyecto](../README.md#-estado-del-proyecto)). Para completarlo, sigue la [sección 5](#5-paso-a-paso-de-despliegue-completo).
> - **Intento del 3/12/2026:** falló con `SkuNotAvailable` porque la serie B está bloqueada para la suscripción, y no se creó nada. VM-02 pasó a **`Standard_D2als_v7`** (NVMe), ver la [sección 3](#3-tamaño-de-vm-recomendado).
> - **Diagramas del ambiente completo:** [architecture.svg](architecture.svg) · [network.svg](network.svg) · [app-service.svg](app-service.svg).

## Índice
1. [Arquitectura y diagrama](#1-arquitectura-y-diagrama)
2. [Recursos creados y costos](#2-recursos-creados-y-costos)
3. [Tamaño de VM recomendado](#3-tamaño-de-vm-recomendado)
4. [Seguridad de la conexión Web App → BD](#4-seguridad-de-la-conexión-web-app--bd)
5. [Paso a paso de despliegue completo](#5-paso-a-paso-de-despliegue-completo)
6. [Quitar el NAT Gateway para ahorrar costos](#6-quitar-el-nat-gateway-para-ahorrar-costos)
7. [Operación: consultas, respaldos y mantenimiento](#7-operación-consultas-respaldos-y-mantenimiento)
8. [Solución de problemas](#8-solución-de-problemas)
9. [Limitaciones y mejoras posibles](#9-limitaciones-y-mejoras-posibles)

---

## 1. Arquitectura y diagrama

![Diagrama del juego de memoria](memory-game.svg)

```
                        Internet (jugadores)
                                │ HTTPS
                                ▼
   ┌───────────── App Service Plan AJS-CO-EU2-ASP-01 (Linux B1) ─────────────┐
   │  ajs-co-eu2-app-01  countdown          ajs-co-eu2-app-02  memory-game   │
   │  (sin VNet)                            Node 22 · VNet Integration       │
   └──────────────────────────────────────────────────────┬──────────────────┘
                                                          │ solo tráfico a IPs privadas
┌───────────────────── VNet AJS-CO-EU2-VNET-01 10.10.0.0/16 ┼──────────────────────────┐
│ ┌─ SNET-03 10.10.11.0/24 · NSG-02 ──────┐                ▼                            │
│ │ Delegada a Microsoft.Web/serverFarms  │  TCP 5432 + TLS   ┌─ SNET-04 10.10.12.0/24 ─┐│
│ │ (la app sale con IP 10.10.11.x)       │ ────────────────► │ NSG-03                  ││
│ └───────────────────────────────────────┘                   │ VM-02 10.10.12.10       ││
│ ┌─ SNET-01 10.10.1.0/24 · NSG-01 ───────┐   SSH 22          │  Docker → postgres:16   ││
│ │ VM-01 bastion (IP pública)            │ ────────────────► │  /datadisk (DATADISK-01)││
│ └───────────────────────────────────────┘                   └────────────┬────────────┘│
└──────────────────────────────────────────────────────────────────────────┼─────────────┘
                                         NAT-01 + PIP-02 ◄─────────────────┘ (solo salida:
                                         (opcional)                           apt, docker pull)
```

| # | Flujo | Qué lo permite |
|---|---|---|
| 1 | El jugador abre `https://ajs-co-eu2-app-02.azurewebsites.net` | Front-end de App Service (HTTPS, TLS 1.2+) |
| 2 | La app consulta o guarda el Top 10 en `10.10.12.10:5432` | **VNet Integration** en `SNET-03` + regla 100 de `NSG-03` + `pg_hba.conf` + TLS |
| 3 | El administrador entra a la VM de BD | SSH al bastion (`NSG-01`) → salto a `10.10.12.10` (regla 110 de `NSG-03`) |
| 4 | La VM de BD instala paquetes (`apt`, `docker pull`) | **NAT Gateway** asociado a `SNET-04` (solo salida, se puede quitar) |
| ✖ | Cualquier otra VM de la VNet intenta llegar a la BD | Bloqueado por `Deny-All-VNet-Inbound` (prioridad 4000) |
| ✖ | Alguien desde Internet intenta llegar a la BD | La VM no tiene IP pública y la regla por defecto `DenyAllInBound` lo bloquea |

**¿Por qué dos subnets?** La VNet Integration de App Service necesita una subnet **delegada** a `Microsoft.Web/serverFarms`, y una subnet delegada no admite VMs. Por eso `SNET-03` queda solo para la integración y la VM va en `SNET-04`.

**¿Por qué solo el tráfico privado?** La Web App tiene `vnetRouteAllEnabled: false`. Solo el tráfico hacia IPs privadas (RFC1918) entra a la VNet. El resto, como la telemetría a Application Insights, sale directo por la red de Azure, así que la Web App **no necesita** el NAT Gateway.

### Cómo funciona el juego

| Nivel | Tablero | Pares | Puntaje base | Penalización por intento fallido | Penalización por segundo |
|---|---|---|---|---|---|
| Fácil | 4×4 | 8 | 10 000 | 150 | 10 |
| Intermedio | 6×6 | 18 | 25 000 | 120 | 8 |
| Difícil | 8×8 | 32 | 50 000 | 100 | 6 |

- **Fórmula:** `puntaje = máx(0, base − penalización·(movimientos − pares) − penalización·segundos)`. Los valores están en [levels.js](../web-apps/memory-game/src/game/levels.js).
- **El servidor manda:** baraja con `crypto`, revela las cartas de una en una y cuenta movimientos y tiempo. El navegador nunca conoce el tablero completo ni envía su puntaje.
- **Registro:** no hay registro de usuarios. Solo se pide el nombre si el puntaje entra en el Top 10 de su nivel.

## 2. Recursos creados y costos

| Recurso | Nombre | Configuración | ≈ USD/mes |
|---|---|---|---|
| Web App | `ajs-co-eu2-app-02` | Node 22 · solo HTTPS · VNet Integration en `SNET-03` · contraseña de la BD como app setting `@secure` | 0 (comparte el plan B1) |
| VM | `AJS-CO-EU2-VM-02` | Ubuntu 24.04 · `Standard_D2als_v7` (2 vCPU / 4 GiB, NVMe) · zona 1 · solo clave SSH · **sin IP pública** | ≈ 62 |
| NIC | `AJS-CO-EU2-NIC-02` | `SNET-04` · IP **estática** `10.10.12.10` | 0 |
| Disco del SO | `AJS-CO-EU2-OSDISK-02` | 30 GB `StandardSSD_LRS` · se borra con la VM | ≈ 2,4 |
| Disco de datos | `AJS-CO-EU2-DATADISK-01` | 32 GB `StandardSSD_LRS` · LUN 0 · caché `ReadOnly` · **`Detach`**: se conserva si se borra la VM | ≈ 2,4 |
| NSG | `AJS-CO-EU2-NSG-03` | Ver la [sección 4](#4-seguridad-de-la-conexión-web-app--bd) | 0 |
| NAT Gateway | `AJS-CO-EU2-NAT-01` | Standard · zona 1 · asociado solo a `SNET-04` · **opcional** (`enableNatGateway`) | ≈ 32 + datos |
| IP pública | `AJS-CO-EU2-PIP-02` | Standard · estática · zona 1 · IP de salida del NAT | ≈ 3,6 |
| **Total adicional** | | con NAT ≈ **103 USD/mes** · sin NAT ≈ **67 USD/mes** | |

> 💡 **Ahorro.** Si apagas la VM con `az vm deallocate`, dejas de pagar el cómputo, pero los discos siguen cobrándose. El NAT Gateway se cobra por hora aunque no haya tráfico: [sección 6](#6-quitar-el-nat-gateway-para-ahorrar-costos).

## 3. Tamaño de VM recomendado

Para PostgreSQL en Docker con la carga de un juego (pocas consultas pequeñas e intermitentes), lo importante es la **RAM**. La CPU sostenida importa poco.

Disponibilidad comprobada el **3/12/2026** con `az vm list-skus -l eastus2` en la suscripción del proyecto (*Microsoft Azure Sponsorship*), en la zona 1:

| Tamaño | vCPU / RAM | Disco | ≈ USD/mes | ¿Disponible? | Veredicto |
|---|---|---|---|---|---|
| Serie B (`B2als_v2`, `B2s`, `B2ms`, `B2as_v2`…) | 2 / 4–8 GiB | SCSI | 27–60 | ❌ `NotAvailableForSubscription` en toda la región | Serían ideales (*burstable*), pero la suscripción no puede usarlos. Este fue el error `SkuNotAvailable` del primer intento de despliegue. |
| Serie v6 (`D2als_v6`, `D2as_v6`…) | 2 / 4–8 GiB | NVMe | 60–70 | ❌ en la zona 1 | — |
| `Standard_F1als_v7` (el del bastion) | 1 / 2 GiB | NVMe | ≈ 30 | ✅ | ⚠️ **Alternativa barata.** Funciona con `PG_SHARED_BUFFERS=512MB` y `PG_EFFECTIVE_CACHE_SIZE=1536MB`, pero con poco margen y una sola vCPU. |
| **`Standard_D2als_v7`** | **2 / 4 GiB** | **NVMe** | **≈ 62** | ✅ | ✅ **Recomendado (en uso).** Propósito general, 4 GiB para `shared_buffers=1GB` con margen. |
| `Standard_F2als_v7` | 2 / 4 GiB | NVMe | ≈ 60 | ✅ | Equivalente al anterior para esta carga (optimizada para cómputo). |
| `Standard_D2as_v7` | 2 / 8 GiB | NVMe | ≈ 75 | ✅ | Solo si el uso crece mucho o si alojas más bases de datos. |

- **Disponibilidad:** compruébala antes de desplegar con `az vm list-skus -l eastus2 --zone --size Standard_D2als_v7 -o table`. La columna *Restrictions* debe estar vacía. Las restricciones dependen de la **suscripción**: en otra suscripción la serie B podría estar disponible.
- **Controlador de disco:** los tamaños v6/v7 **solo** admiten **NVMe** (`dbDiskControllerType = 'NVMe'`). Si alguna vez usas la serie B o v5, cámbialo a `SCSI`.
- **Memoria de PostgreSQL:** el archivo [db/.env.example](../web-apps/memory-game/db/.env.example) trae los valores para 4 GiB: `shared_buffers=1GB`, `effective_cache_size=3GB`, `work_mem=8MB` y `max_connections=50`.

## 4. Seguridad de la conexión Web App → BD

Defensa en profundidad: cada capa bloquea por sí sola lo que no debe pasar.

| Capa | Control | Dónde se define |
|---|---|---|
| **Red: exposición** | La VM **no tiene IP pública**. Solo se llega a ella por la VNet. | [main.bicep](../main.bicep) (sección 7) |
| **Red: origen** | `NSG-03` permite 5432 **solo** desde `SNET-03` (la salida de la Web App), 22 **solo** desde el bastion, y **deniega el resto de la VNet** (prioridad 4000). | [main.bicep](../main.bicep) (`nsgDb`) |
| **Red: escucha** | PostgreSQL escucha **solo** en `10.10.12.10` (`listen_addresses`). Usa `network_mode: host`, así que `ufw` aplica y `pg_hba` ve la IP real del cliente. | [db/docker-compose.yml](../web-apps/memory-game/db/docker-compose.yml) |
| **Autenticación** | `pg_hba.conf` solo acepta `hostssl memory_game memory_app 10.10.11.0/24 scram-sha-256`. El superusuario `postgres` solo entra por el socket local del contenedor (`peer`). Todo lo demás: `reject`. | [db/pg_hba.conf](../web-apps/memory-game/db/pg_hba.conf) |
| **Cifrado** | TLS obligatorio (mínimo TLS 1.2; se negocia 1.3). La app **verifica** el certificado del servidor (`rejectUnauthorized: true`) contra `PG_CA_CERT_B64`, cuyo SAN es `IP:10.10.12.10`. Un servidor impostor dentro de la VNet es rechazado. | [src/db/pool.js](../web-apps/memory-game/src/db/pool.js) |
| **Mínimo privilegio** | El rol `memory_app` solo tiene `SELECT` e `INSERT` sobre `scores`. No puede borrar, modificar ni crear tablas. Tiene `CONNECTION LIMIT 20`. | [db/init.sql](../web-apps/memory-game/db/init.sql) |
| **Secretos** | La contraseña no está en el repositorio. Viaja así: variable de entorno `MEMORY_GAME_DB_PASSWORD` → parámetro `@secure` → app setting `PGPASSWORD`, cifrado en reposo por App Service. No queda en el historial de despliegues. En la BD se guarda como hash SCRAM-SHA-256. | [dev.bicepparam](../environments/dev.bicepparam), [web-app](../modules/web-app/main.bicep) (`secureAppSettings`) |
| **Validación de datos** | Consultas **parametrizadas**. El nombre se valida en la app (`^[\p{L}\p{N} _.-]{1,20}$`) y con un `CHECK` en la tabla. El nivel se valida contra una lista blanca. | [routes/games.js](../web-apps/memory-game/src/routes/games.js), [init.sql](../web-apps/memory-game/db/init.sql) |
| **Aplicación** | `helmet` (CSP estricta, HSTS), *rate limit* por IP, cuerpo JSON de máximo 1 KB, sin *stack traces* en las respuestas. `/healthz` no expone detalles internos. | [src/app.js](../web-apps/memory-game/src/app.js) |
| **Auditoría** | `log_connections` y `log_disconnections` en PostgreSQL (`docker compose logs db`). Logs HTTP y de consola de la Web App en Log Analytics. | [db/docker-compose.yml](../web-apps/memory-game/db/docker-compose.yml) |

## 5. Paso a paso de despliegue completo

Todos los comandos se ejecutan en **Ubuntu (WSL)**, desde la raíz del proyecto, salvo los que se indican **en la VM**.

> ⚠️ `deploy.sh` y `deploy-app.sh` crean recursos con **costo** y solo debe ejecutarlos una persona.

| Etapa | Pasos | Dónde |
|---|---|---|
| Desplegar la infraestructura | 5.1 – 5.4 | WSL |
| Preparar la VM-02: sistema, disco, Docker, `psql`, Azure CLI, TLS, PostgreSQL, BD | 5.5 – 5.14 ([todo en uno](#comandos-de-la-vm-02-todo-en-uno)) | VM (por SSH) |
| Conectar la Web App y publicar el juego | 5.15 – 5.17 | WSL |
| Firewall opcional en la VM | 5.18 | VM |

### 5.1 Requisitos

- Lo del [README principal](../README.md#requisitos): Azure CLI + Bicep, `az login` con rol Contributor, una clave SSH en `~/.ssh/` y `zip`.
- `openssl` y `base64`, que ya vienen en Ubuntu.
- La infraestructura base desplegada, o se despliega toda junta en el paso 5.4.

### 5.2 Variables de entorno

```bash
cd ~/azure/azure-academy
az login && az account show --query "{sub:name, id:id}" -o table

export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"
# Contraseña del rol memory_app (la app la usa para conectarse).
# 👉 Guárdala en tu gestor de contraseñas: la necesitas de nuevo en el paso 5.13.
export MEMORY_GAME_DB_PASSWORD="$(openssl rand -base64 24 | tr -d '/+=')"
```

`MEMORY_GAME_DB_CA_CERT` se deja vacía por ahora: el certificado de la BD todavía no existe. Mientras tanto, los scripts muestran un aviso y la app usaría TLS sin verificar.

### 5.3 Validar y simular

```bash
az vm list-skus -l eastus2 --zone --size Standard_D2als_v7 -o table   # que no tenga restricciones
./scripts/validate.sh
./scripts/whatif.sh
```

Revisa en el what-if:

| Esperado | Recurso |
|---|---|
| `+` crear | `NSG-03`, `NAT-01`, `PIP-02`, `NIC-02`, `VM-02` (con `DATADISK-01`), `ajs-co-eu2-app-02` |
| `~` modificar | VNet: `SNET-03` recibe la **delegación** `Microsoft.Web/serverFarms`; `SNET-04` pasa de `NSG-02` a **`NSG-03`** y recibe el NAT Gateway |
| `=` / ruido | `ajs-co-eu2-app-01` (countdown) **no debe cambiar su configuración** |

### 5.4 Desplegar la infraestructura

```bash
./scripts/deploy.sh
```

Al terminar, el script muestra los outputs. Anota `dbSshCommand`, `memoryGameUrl` y `natGatewayPublicIp`.

### 5.5 Conectarse al bastion y, desde él, a la VM de BD

> 🧰 **Pasos 5.5 a 5.14: preparar la VM-02.** Se instala todo lo necesario: sistema base, disco de datos, Docker, cliente de PostgreSQL, Azure CLI (opcional), certificado TLS, PostgreSQL y la base del juego.
> - Los bloques marcados **WSL** se ejecutan en tu equipo; el resto, **dentro de la VM** (`azureuser@AJS-CO-EU2-VM-02`).
> - ⚠️ Toda la instalación necesita salida a Internet, es decir, el **NAT Gateway activo** (`enableNatGateway = true`).
> - ¿Prefieres pegarlo todo de una vez? Usa el [bloque «todo en uno»](#comandos-de-la-vm-02-todo-en-uno).

#### Cómo funciona la conexión

```
 Tu equipo (WSL)                Bastion                            VM de BD
 ~/.ssh/id_ed25519   ──SSH──►   AJS-CO-EU2-VM-01         ──SSH──►  AJS-CO-EU2-VM-02
 (clave PRIVADA)       :22      IP pública (PIP-01)         :22    10.10.12.10 · SIN IP pública
                                10.10.1.x · SNET-01                SNET-04
                                NSG-01: solo tu IP                 NSG-03: solo desde 10.10.1.0/24
```

| Dato | Valor | Dónde se define |
|---|---|---|
| Resource group | `AJS-CO-EU2-RG-01` | output `resourceGroupName` |
| Bastion | VM `AJS-CO-EU2-VM-01` · IP pública `AJS-CO-EU2-PIP-01` · subnet `SNET-01` (`10.10.1.0/24`) | output `bastionPublicIp` |
| VM de BD | VM `AJS-CO-EU2-VM-02` · NIC `AJS-CO-EU2-NIC-02` · IP privada fija `10.10.12.10` · subnet `SNET-04` | output `dbPrivateIp` |
| Usuario SSH (las dos VMs) | `azureuser` | `adminUsername` en [main.bicep](../main.bicep) |
| Clave SSH | La **misma clave pública** en las dos VMs: `~/.ssh/id_ed25519.pub` (o `id_rsa.pub`) de tu WSL | [deploy.sh](../scripts/deploy.sh) |
| SSH al bastion | Solo desde tu IP pública (`ALLOWED_SSH_IP`): regla `Allow-SSH-From-Admin` de `NSG-01` | [main.bicep](../main.bicep) (`nsgPublic`) |
| SSH a la VM de BD | Solo desde la subnet del bastion: regla `Allow-SSH-From-Bastion-Subnet` (110) de `NSG-03` | [main.bicep](../main.bicep) (`nsgDb`) |

> 🔑 **Lo importante.** La VM-02 no tiene IP pública, así que **no se puede entrar directo desde tu equipo**. Hay que pasar por el bastion.
> - Tu **clave privada solo está en tu WSL**. El bastion **no la tiene**, y **no debes copiarla ahí**.
> - Con `ssh -J`, el bastion solo **reenvía** la conexión, y tu WSL se autentica directamente contra la VM-02.
> - Con la opción de dos saltos (`ssh -A`), el bastion usa tu clave a través del *agent* sin guardarla.

#### 5.5.1 Identificar nombres e IPs

**WSL:**

```bash
cd ~/azure/azure-academy

# 1. ¿Estás en la suscripción correcta?
az account show --query "{suscripcion:name, usuario:user.name}" -o table

# 2. Ver todos los outputs del despliegue (nombres, IPs y comandos SSH ya armados)
az deployment sub show --name azcourse-dev \
  --query "properties.outputs.{rg:resourceGroupName.value, bastionIp:bastionPublicIp.value, bastionSsh:bastionSshCommand.value, dbIp:dbPrivateIp.value, dbSsh:dbSshCommand.value}" -o json

# 3. Guardar en variables lo que se usa en los pasos siguientes
RG="$(az deployment sub show --name azcourse-dev --query properties.outputs.resourceGroupName.value -o tsv)"
BASTION="$(az deployment sub show --name azcourse-dev --query properties.outputs.bastionPublicIp.value -o tsv)"
DB_IP="$(az deployment sub show --name azcourse-dev --query properties.outputs.dbPrivateIp.value -o tsv)"
echo "Resource group : $RG"         # AJS-CO-EU2-RG-01
echo "Bastion (pública): $BASTION"  # p. ej. 20.x.x.x
echo "VM de BD (privada): $DB_IP"   # 10.10.12.10

# 4. Las VMs: nombre, estado, IP privada, IP pública y tamaño
az vm list -g "$RG" -d \
  --query "[].{VM:name, Estado:powerState, IP_privada:privateIps, IP_publica:publicIps, Tamano:hardwareProfile.vmSize}" -o table
```

Salida esperada del punto 4:

| VM | Estado | IP_privada | IP_publica | Tamano |
|---|---|---|---|---|
| `AJS-CO-EU2-VM-01` (bastion) | `VM running` | `10.10.1.x` | la misma de `$BASTION` | `Standard_F1als_v7` |
| `AJS-CO-EU2-VM-02` (BD) | `VM running` | `10.10.12.10` | *(vacío: no tiene)* | `Standard_D2als_v7` |

> Si `$DB_IP` sale vacío o `AJS-CO-EU2-VM-02` no aparece, la VM de BD no se creó: vuelve al paso 5.4.

#### 5.5.2 Comprobaciones previas

Estas son las causas más comunes de que el SSH falle. **WSL:**

```bash
# a) Las dos VMs deben estar encendidas ("VM running"). Si dicen "VM deallocated":
az vm start -g "$RG" -n AJS-CO-EU2-VM-01
az vm start -g "$RG" -n AJS-CO-EU2-VM-02

# b) Tu IP pública actual debe ser la permitida en NSG-01 (cambia si cambias de red o de ISP)
echo "Mi IP actual: $(curl -s https://api.ipify.org)"
az network nsg rule show -g "$RG" --nsg-name AJS-CO-EU2-NSG-01 -n Allow-SSH-From-Admin \
  --query "{regla:name, puerto:destinationPortRange, origenPermitido:sourceAddressPrefix}" -o table

# c) Tu clave SSH existe y es la que se desplegó
ls -l ~/.ssh/id_ed25519 ~/.ssh/id_ed25519.pub
ssh-keygen -lf ~/.ssh/id_ed25519.pub           # huella de tu clave local
```

Si **tu IP no coincide** con `origenPermitido`, actualiza la regla con un redespliegue. Las variables de los pasos 5.2 y 5.15 deben estar definidas, como en cualquier `deploy.sh`:

```bash
export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"
./scripts/deploy.sh
```

#### 5.5.3 Entrar al bastion

**WSL:**

```bash
ssh azureuser@"$BASTION"
```

La primera vez pregunta `Are you sure you want to continue connecting (yes/no)?`: responde `yes`.

**Bastion.** Comprueba que estás en el bastion y que llega al SSH de la VM de BD:

```bash
hostname                    # AJS-CO-EU2-VM-01
hostname -I                 # 10.10.1.x
nc -zv -w3 10.10.12.10 22   # "Connection to 10.10.12.10 22 port [tcp/ssh] succeeded!"
nc -zv -w3 10.10.12.10 5432 # debe FALLAR: el 5432 solo se abre a la Web App (SNET-03)
exit                        # vuelve a tu WSL
```

> El bastion es solo un **punto de paso**: no se instala nada en él.

#### 5.5.4 Entrar a la VM de BD desde el bastion

Hay dos formas. Las dos terminan en el mismo sitio: `azureuser@AJS-CO-EU2-VM-02`.

**Opción A (recomendada): un solo comando desde WSL**

```bash
ssh -J azureuser@"$BASTION" azureuser@10.10.12.10
```

- `-J` (*ProxyJump*) significa "salta por el bastion". Es lo mismo que el output `dbSshCommand`.
- La primera vez pregunta dos veces `yes/no`: una por el bastion y otra por la VM-02. Responde `yes` las dos.

**Opción B: en dos pasos (primero el bastion, después la VM de BD)**

Como el bastion **no tiene tu clave privada**, debes entrar con *agent forwarding* (`-A`). Así el bastion usa la clave de tu WSL sin copiarla.

**WSL:**

```bash
eval "$(ssh-agent -s)"            # inicia el agente SSH
ssh-add ~/.ssh/id_ed25519         # carga tu clave en el agente
ssh-add -l                        # debe listar tu clave
ssh -A azureuser@"$BASTION"       # -A = reenvía el agente al bastion
```

**Bastion:**

```bash
ssh-add -l                        # debe listar la MISMA clave (llega reenviada desde WSL)
ssh azureuser@10.10.12.10         # salto a la VM de BD
```

> Sin `-A`, el segundo `ssh` falla con `Permission denied (publickey)`. **No lo arregles copiando tu clave privada al bastion**: usa `-A` o la opción A.

#### 5.5.5 Verificar que estás en la VM de BD

**VM:**

```bash
hostname                    # AJS-CO-EU2-VM-02
hostname -I                 # 10.10.12.10
whoami                      # azureuser
lsb_release -ds             # Ubuntu 24.04.x LTS
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT   # SO de 30 GB + disco de datos de 32 GB sin montar (se monta en 5.7)

# Salida a Internet por el NAT Gateway (la necesitan apt y docker pull)
curl -sI -m 10 https://download.docker.com | head -n 1   # HTTP/2 200
curl -s -m 10 https://api.ipify.org; echo                # debe ser la IP de AJS-CO-EU2-PIP-02 (la del NAT)
```

Si el `curl` se cuelga o da timeout, no hay NAT Gateway: revisa `enableNatGateway = true` ([sección 6](#volver-a-activarlo-mantenimiento)). Para comparar la IP de salida, en **WSL**:

```bash
az network public-ip show -g "$RG" -n AJS-CO-EU2-PIP-02 --query ipAddress -o tsv
```

#### 5.5.6 (Opcional) Atajos en `~/.ssh/config`

Así no tienes que recordar IPs ni flags. **WSL:**

```bash
cat >> ~/.ssh/config <<EOF

Host azacademy-bastion
    HostName $BASTION
    User azureuser
    IdentityFile ~/.ssh/id_ed25519

Host azacademy-db
    HostName 10.10.12.10
    User azureuser
    IdentityFile ~/.ssh/id_ed25519
    ProxyJump azacademy-bastion
EOF
chmod 600 ~/.ssh/config
```

A partir de ahí:

| Para | Comando |
|---|---|
| Entrar al bastion | `ssh azacademy-bastion` |
| Entrar a la VM de BD | `ssh azacademy-db` |
| Copiar archivos a la VM de BD (paso 5.12) | `scp -r web-apps/memory-game/db azacademy-db:~/memory-game-db` |
| Traer el certificado (paso 5.15) | `scp azacademy-db:/datadisk/postgres/certs/server.crt ./server.crt` |

> Si la IP pública del bastion cambia (por ejemplo, porque se recreó), actualiza `HostName` en `~/.ssh/config`.

#### 5.5.7 Si la conexión falla

Agrega `-v` al comando (por ejemplo `ssh -v -J azureuser@"$BASTION" azureuser@10.10.12.10`): la salida muestra en qué salto se corta.

| Síntoma | En qué salto | Causa probable | Solución |
|---|---|---|---|
| `Connection timed out` al conectar a `$BASTION` | WSL → bastion | Tu IP no es la de `NSG-01`, o el bastion está apagado | Paso 5.5.2 (a) y (b) |
| `Permission denied (publickey)` en el bastion | WSL → bastion | La clave local no es la desplegada, o el usuario no es `azureuser` | `ssh -i ~/.ssh/<tu-clave> azureuser@"$BASTION"` · paso 5.5.2 (c) |
| Llegas al bastion pero `10.10.12.10` da timeout | bastion → VM-02 | La VM-02 está apagada o no existe | `az vm list -g "$RG" -d -o table` · `az vm start …` |
| `Permission denied (publickey)` en `10.10.12.10` | bastion → VM-02 | Opción B sin `-A` o sin `ssh-add` | Usa la opción A, o `ssh-add` + `ssh -A` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | cualquiera | Se recreó la VM y cambió su huella | `ssh-keygen -R "$BASTION"` y/o `ssh-keygen -R 10.10.12.10`, y vuelve a entrar |

#### ✅ Qué sigue

Ya dentro de la VM de BD (`azureuser@AJS-CO-EU2-VM-02`), prepárala en este orden:

| Orden | Paso | Dónde |
|---|---|---|
| 1 | 5.6 Sistema operativo, 5.8 Docker, 5.9 `psql` y 5.10 Azure CLI, o todo junto con el [bloque «todo en uno»](#comandos-de-la-vm-02-todo-en-uno) | VM |
| 2 | Salir (`exit`) y volver a entrar (paso 5.5.4) para que aplique el grupo `docker` | WSL → VM |
| 3 | 5.7 Formatear y montar el disco de datos | VM |
| 4 | 5.11 Certificado TLS | VM |
| 5 | 5.12 Copiar los archivos de la BD (**WSL**, en otra terminal) y arrancar PostgreSQL (**VM**) | WSL + VM |
| 6 | 5.13 Crear la BD y 5.14 verificar | VM |
| 7 | 5.15 – 5.17 Certificado en la Web App, publicar y verificar | WSL |

> 💡 Mantén **dos terminales de WSL** abiertas: una conectada a la VM de BD y otra en `~/azure/azure-academy` para `scp`, `az` y `deploy.sh`. En la segunda, vuelve a definir las variables del paso 5.5.1 (`RG`, `BASTION`): las variables no pasan de una terminal a otra.

### 5.6 Preparar el sistema operativo

Actualiza Ubuntu, instala las herramientas base y deja activas las actualizaciones automáticas de seguridad.

**VM:**

```bash
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
sudo apt-get install -y ca-certificates curl gnupg lsb-release jq unzip htop parted net-tools

# Zona horaria (los logs de PostgreSQL y los respaldos usan la hora local)
sudo timedatectl set-timezone America/Bogota
timedatectl | grep "Time zone"

# Actualizaciones automáticas de seguridad (vienen activas en la imagen de Azure: se comprueba)
sudo apt-get install -y unattended-upgrades
systemctl is-enabled unattended-upgrades    # enabled

# ¿La actualización pide reiniciar?
[ -f /var/run/reboot-required ] && echo "⚠️  Reinicia con: sudo reboot  (y vuelve a entrar con el paso 5.5)" || echo "✅ No hace falta reiniciar"
```

### 5.7 Formatear y montar el disco de datos en `/datadisk`

**VM:**

```bash
# 1. Identificar el disco de datos (LUN 0, 32 GB, sin particiones)
#    D2als_v7 usa NVMe: el SO suele ser /dev/nvme0n1 y el disco de datos /dev/nvme0n2.
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT
ls -l /dev/disk/azure/data/by-lun/ 2>/dev/null       # enlaces por LUN (paquete azure-vm-utils de Ubuntu)
DISK=/dev/disk/azure/data/by-lun/0                    # NVMe (v6/v7)
[ -e "$DISK" ] || DISK=/dev/disk/azure/scsi1/lun0     # SCSI (serie B / v5), por si cambias de tamaño
[ -e "$DISK" ] || DISK=/dev/nvme0n2                   # sin enlaces: usa el disco de 32 GB que muestra lsblk
readlink -f "$DISK"                                   # p. ej. /dev/nvme0n2 (comprueba que sea el de 32 GB)

# 2. Partición GPT + ext4 con etiqueta
sudo parted "$DISK" --script mklabel gpt mkpart pgdata ext4 0% 100%
sudo partprobe "$DISK"; sleep 2
PART="$(readlink -f "$DISK")"; [[ "$PART" == *nvme* ]] && PART="${PART}p1" || PART="${PART}1"
sudo mkfs.ext4 -L pgdata "$PART"

# 3. Montaje permanente por UUID (nofail: la VM arranca aunque el disco falle)
sudo mkdir -p /datadisk
UUID="$(sudo blkid -s UUID -o value "$PART")"
echo "UUID=$UUID /datadisk ext4 defaults,nofail,noatime 0 2" | sudo tee -a /etc/fstab
sudo mount -a && df -h /datadisk

# 4. Carpetas de PostgreSQL
sudo mkdir -p /datadisk/postgres/{data,certs} /datadisk/backups
```

> ⚠️ Haz `mkfs` **solo la primera vez**: borra el disco. Si recreas la VM y vuelves a conectar el mismo disco (tiene `deleteOption: Detach`), solo repite el punto 3.

### 5.8 Instalar Docker Engine + Docker Compose (repositorio oficial)

**VM:**

```bash
# Repositorio oficial de Docker para Ubuntu 24.04 (noble)
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Rotación de logs para todos los contenedores (evita llenar el disco del SO)
echo '{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }' \
  | sudo tee /etc/docker/daemon.json
sudo systemctl enable --now docker containerd
sudo systemctl restart docker

# Usar docker sin sudo
sudo usermod -aG docker "$USER"
exit   # sal y vuelve a entrar (paso 5.5) para que aplique el grupo docker
```

Al volver a entrar, comprueba la instalación y descarga la imagen de PostgreSQL mientras tengas NAT:

```bash
docker version --format 'Docker {{.Server.Version}}' && docker compose version
docker run --rm hello-world                 # "Hello from Docker!"
docker pull postgres:16
docker run --rm postgres:16 id postgres     # debe mostrar uid=999(postgres) gid=999(postgres)
```

### 5.9 Instalar el cliente de PostgreSQL

PostgreSQL (el servidor) corre **en Docker**. En la VM solo se instala el **cliente**: `psql` y `pg_isready`, para diagnóstico y pruebas. Viene en los repositorios de Ubuntu 24.04.

**VM:**

```bash
sudo apt-get install -y postgresql-client-16
psql --version && pg_isready --version      # psql (PostgreSQL) 16.x
```

### 5.10 (Opcional) Instalar Azure CLI

Sirve para operar Azure **desde la VM**: por ejemplo, sacar un *snapshot* del disco de datos antes de un mantenimiento. La VM no tiene identidad administrada, así que se inicia sesión con tu usuario por *device code*. **Cierra la sesión al terminar**, para no dejar credenciales en el servidor.

**VM:**

```bash
# Instalador oficial de Microsoft (agrega su repositorio apt e instala azure-cli)
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
az version -o table

# Iniciar sesión: muestra una URL y un código para abrir en el navegador de tu equipo
az login --use-device-code
az account show --query "{suscripcion:name, usuario:user.name}" -o table

# Ejemplo: snapshot del disco de datos (respaldo del disco completo)
az snapshot create -g AJS-CO-EU2-RG-01 -n "AJS-CO-EU2-DATADISK-01-SNAP-$(date +%Y%m%d)" \
  --source AJS-CO-EU2-DATADISK-01 --sku Standard_LRS -o table

az logout                                   # ⚠️ no dejes la sesión iniciada en el servidor
```

> 💰 Un snapshot de 32 GB cuesta ≈ 1,6 USD/mes mientras exista. Bórralo cuando ya no lo necesites: `az snapshot delete -g AJS-CO-EU2-RG-01 -n <nombre>`.

### 5.11 Generar el certificado TLS del servidor

**VM:**

```bash
cd /tmp
openssl req -x509 -newkey rsa:3072 -nodes -days 825 \
  -subj "/CN=memory-game-db" \
  -addext "subjectAltName=IP:10.10.12.10" \
  -keyout server.key -out server.crt
sudo mv server.key server.crt /datadisk/postgres/certs/
sudo chown 999:999 /datadisk/postgres/certs/server.key /datadisk/postgres/certs/server.crt
sudo chmod 600 /datadisk/postgres/certs/server.key
sudo chmod 644 /datadisk/postgres/certs/server.crt
openssl x509 -in /datadisk/postgres/certs/server.crt -noout -subject -ext subjectAltName -enddate
```

- La **clave privada** (`server.key`) nunca sale de la VM.
- El **certificado** (`server.crt`) es público: la app lo usa para verificar que habla con este servidor.
- Vence en 825 días. Para renovarlo, repite este paso, ejecuta `docker compose restart db` y luego el paso 5.15.

### 5.12 Copiar los archivos de la BD y arrancar PostgreSQL

**WSL**, en la raíz del proyecto, en **otra terminal** (la de la VM sigue abierta):

```bash
cd ~/azure/azure-academy
BASTION="$(az deployment sub show --name azcourse-dev --query properties.outputs.bastionPublicIp.value -o tsv)"
scp -J "azureuser@$BASTION" -r web-apps/memory-game/db azureuser@10.10.12.10:~/memory-game-db
```

Otra vez **en la VM**:

```bash
cd ~/memory-game-db
cp .env.example .env && chmod 600 .env
# Contraseña del superusuario postgres (distinta a la de memory_app):
sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -base64 24 | tr -d '/+=')|" .env
grep -c '^POSTGRES_PASSWORD=.\+' .env     # debe imprimir 1

docker compose up -d
docker compose ps                          # STATUS: healthy (espera ~10 s)
docker compose logs db | tail -20          # "database system is ready to accept connections"
sudo ss -ltnp | grep 5432                  # debe escuchar SOLO en 10.10.12.10:5432
```

> 💡 La contraseña de `postgres` solo se usa al crear el clúster, y ese usuario solo entra por el socket local (`peer`). Aun así, consérvala en `.env`, con `chmod 600`.

### 5.13 Crear la base de datos del juego

**VM.** Usa la **misma** contraseña que `MEMORY_GAME_DB_PASSWORD` del paso 5.2. `read -s` evita que quede en el historial de bash:

```bash
cd ~/memory-game-db
read -rsp "Contraseña de memory_app (MEMORY_GAME_DB_PASSWORD): " MEMORY_GAME_DB_PASSWORD; echo
docker compose exec -T -u postgres db \
  psql -v app_password="$MEMORY_GAME_DB_PASSWORD" -f - < init.sql

# Prueba de seguridad con el cliente psql del host (paso 5.9):
# memory_app desde la propia VM (10.10.12.10) debe ser RECHAZADO por pg_hba, porque solo
# se admite 10.10.11.0/24 (la Web App). Se espera: "no pg_hba.conf entry for host 10.10.12.10".
PGPASSWORD="$MEMORY_GAME_DB_PASSWORD" psql \
  "host=10.10.12.10 dbname=memory_game user=memory_app sslmode=require" -c 'select 1' || true
unset MEMORY_GAME_DB_PASSWORD
```

Debe terminar con `✅ Base de datos memory_game lista`. Comprobación:

```bash
docker compose exec -u postgres db psql -d memory_game -c '\dp scores'
# memory_app=ar/postgres   →  a = INSERT, r = SELECT (nada más)
```

### 5.14 Verificar la VM

**VM.** Checklist con la salida esperada de cada comando:

```bash
lsb_release -ds                                   # Ubuntu 24.04.x LTS
df -h /datadisk                                   # /dev/nvme0n2p1  32G ... /datadisk
grep datadisk /etc/fstab                          # UUID=... /datadisk ext4 defaults,nofail,noatime 0 2
systemctl is-enabled docker                       # enabled
docker compose version                            # Docker Compose version v5.x (o la que instale el repositorio)
psql --version                                    # psql (PostgreSQL) 16.x
cd ~/memory-game-db && docker compose ps          # memory-game-db ... Up ... (healthy)
sudo ss -ltnp | grep 5432                         # LISTEN ... 10.10.12.10:5432 (y nada en 0.0.0.0)
pg_isready -h 10.10.12.10 -p 5432                 # 10.10.12.10:5432 - accepting connections
docker compose exec -u postgres db psql -d memory_game -c '\dp scores'   # memory_app=ar/postgres
ls -l /datadisk/postgres/certs                    # server.crt (644) y server.key (600) de 999:999
```

Prueba de reinicio: PostgreSQL y el disco deben volver solos.

```bash
sudo reboot
# … vuelve a entrar (paso 5.5) después de ~1 minuto:
df -h /datadisk && cd ~/memory-game-db && docker compose ps     # montado y (healthy)
```

Si todo está bien, la VM queda lista. Los pasos siguientes se ejecutan en **WSL**.

### 5.15 Cargar el certificado en la Web App y redesplegar

En **WSL** (si abriste otra terminal, define otra vez `BASTION` como en el paso 5.5):

```bash
scp -J "azureuser@$BASTION" azureuser@10.10.12.10:/datadisk/postgres/certs/server.crt ./server.crt
openssl x509 -in server.crt -noout -ext subjectAltName      # IP Address:10.10.12.10
export MEMORY_GAME_DB_CA_CERT="$(base64 -w0 server.crt)"
./scripts/deploy.sh          # solo actualiza los app settings de app-02 (PG_CA_CERT_B64)
rm server.crt                # (es público, pero no hace falta guardarlo; *.crt está en .gitignore)
```

> 🔁 Cada vez que ejecutes `deploy.sh` deben estar definidas `MEMORY_GAME_DB_PASSWORD` y `MEMORY_GAME_DB_CA_CERT`. Si una falta, el app setting queda vacío y el Top 10 deja de funcionar. Puedes guardarlas en un archivo fuera del repositorio con `chmod 600` y cargarlas con `source`.

### 5.16 Publicar el juego

```bash
./scripts/deploy-app.sh memory-game
```

El script toma del output `webApps` la Web App que le corresponde (`ajs-co-eu2-app-02`), empaqueta el código (sin `db/`, `test/` ni `node_modules/`) y App Service ejecuta `npm install`. countdown se sigue publicando igual: `./scripts/deploy-app.sh countdown`.

### 5.17 Verificar de punta a punta

```bash
URL="$(az deployment sub show --name azcourse-dev --query properties.outputs.memoryGameUrl.value -o tsv)"
curl -s "$URL/healthz"                       # {"status":"ok"}
curl -s "$URL/healthz?deep=1"                # {"status":"ok","db":"ok"}  ← la app llega a la BD con TLS
curl -s "$URL/api/leaderboard?level=facil"   # {"level":"facil","top":[]}
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$URL/api/games" \
  -H 'Content-Type: application/json' -d '{"level":"imposible"}'      # 400
```

Después:

1. Abre `$URL` en el navegador y juega una partida en **cada nivel**. Guarda tu nombre y comprueba que aparece en la pestaña de su nivel.
2. En la VM, revisa la conexión: `docker compose logs db | grep memory_app`. Debe aparecer `SSL enabled (protocol=TLSv1.3 …)` desde una IP `10.10.11.x`.
3. Prueba de red: desde el **bastion**, `nc -zv -w3 10.10.12.10 5432` debe **fallar**, porque solo `SNET-03` puede llegar al 5432.
4. NSG efectivo: `az network nic list-effective-nsg -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-NIC-02 -o table`.

### 5.18 (Opcional) Firewall de la VM con `ufw`

Es una segunda barrera además del NSG. Como PostgreSQL usa `network_mode: host`, `ufw` sí lo filtra. **Agrega la regla SSH antes de activarlo**:

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow from 10.10.1.0/24  to any port 22   proto tcp   # bastion
sudo ufw allow from 10.10.11.0/24 to any port 5432 proto tcp   # Web App (VNet Integration)
sudo ufw enable && sudo ufw status numbered
```

### Comandos de la VM-02: todo en uno

Resumen para **pegar de una vez en la VM** (después del paso 5.5) los pasos 5.6, 5.8, 5.9 y 5.10, es decir, el sistema, Docker, el cliente de PostgreSQL y Azure CLI. Tarda unos 5 minutos.

- **No incluye el paso 5.7** (formatear el disco), porque **borra datos** y conviene revisarlo a mano.
- **Tampoco incluye** `az login`, ni los pasos 5.11 a 5.14 (certificado, PostgreSQL, BD y verificación). Esos van después, en orden.

Pega el bloque completo. Crea `~/setup-vm.sh` y lo ejecuta; si un paso falla, el script se detiene sin cerrar tu sesión SSH:

```bash
cat > ~/setup-vm.sh <<'SCRIPT'
#!/usr/bin/env bash
# ======================= VM-02: instalación base =======================
set -euo pipefail
# --- 5.6 Sistema operativo ---
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y
sudo apt-get install -y ca-certificates curl gnupg lsb-release jq unzip htop parted net-tools unattended-upgrades
sudo timedatectl set-timezone America/Bogota

# --- 5.8 Docker Engine + Compose ---
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
echo '{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }' | sudo tee /etc/docker/daemon.json
sudo systemctl enable --now docker containerd
sudo systemctl restart docker
sudo usermod -aG docker "$USER"
sudo docker pull postgres:16

# --- 5.9 Cliente PostgreSQL ---
sudo apt-get install -y postgresql-client-16

# --- 5.10 Azure CLI (opcional: borra esta línea si no la quieres) ---
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# --- Resumen ---
set +e
echo "Docker:    $(sudo docker version --format '{{.Server.Version}}')"
echo "Compose:   $(docker compose version --short)"
echo "psql:      $(psql --version)"
echo "Azure CLI: $(az version --query '"azure-cli"' -o tsv 2>/dev/null || echo 'no instalado')"
[ -f /var/run/reboot-required ] && echo "⚠️  Hace falta reiniciar: sudo reboot"
echo "✅ Listo. Sal (exit) y vuelve a entrar para usar docker sin sudo. Sigue con el paso 5.7."
SCRIPT
bash ~/setup-vm.sh 2>&1 | tee ~/setup-vm.log
```

Si algo falla, revisa `~/setup-vm.log`. Corregido el problema, puedes volver a ejecutar `bash ~/setup-vm.sh`: los pasos se pueden repetir sin problema.

## 6. Quitar el NAT Gateway para ahorrar costos

El NAT Gateway cuesta ≈ **36 USD/mes** (incluida su IP) aunque no haya tráfico. Solo se necesita para que la VM descargue cosas de Internet.

| | Con NAT Gateway | Sin NAT Gateway |
|---|---|---|
| Juego y Top 10 (app → BD) | ✅ | ✅ (la conexión es privada y no usa el NAT) |
| SSH desde el bastion | ✅ | ✅ |
| `apt update/upgrade`, actualizaciones automáticas de seguridad | ✅ | ❌ |
| `docker pull` (actualizar la imagen de PostgreSQL) | ✅ | ❌ |

**Cuándo quitarlo:** después del paso 5.17, con Docker instalado y la imagen `postgres:16` ya descargada.

### Pasos

1. Desactívalo en [dev.bicepparam](../environments/dev.bicepparam):
   ```bicep
   param enableNatGateway = false
   ```
2. Redespliega. Esto **desasocia** el NAT de `SNET-04`. Con las variables de entorno de los pasos 5.2 y 5.15 definidas:
   ```bash
   ./scripts/whatif.sh     # ~ VNet: SNET-04 sin natGateway
   ./scripts/deploy.sh
   ```
3. Bicep despliega en modo *incremental* y **no borra** recursos. Bórralos a mano (primero el NAT, luego su IP):
   ```bash
   az network nat gateway delete -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-NAT-01
   az network public-ip delete   -g AJS-CO-EU2-RG-01 -n AJS-CO-EU2-PIP-02
   az resource list -g AJS-CO-EU2-RG-01 --query "[?contains(name,'NAT') || name=='AJS-CO-EU2-PIP-02'].name" -o tsv   # vacío
   ```
4. Verifica:
   ```bash
   # En la VM: sin salida a Internet (se espera que falle por timeout)
   curl -m 5 -sI https://download.docker.com || echo "sin salida a Internet: OK"
   # En WSL: el juego sigue funcionando
   curl -s "$URL/healthz?deep=1"      # {"status":"ok","db":"ok"}
   ```

### Volver a activarlo (mantenimiento)

Para aplicar parches o actualizar la imagen, vuelve a poner `enableNatGateway = true` y ejecuta `./scripts/deploy.sh`. Se recrean el NAT y su IP, **con una IP pública distinta**. Después:

```bash
# En la VM
sudo apt-get update && sudo apt-get upgrade -y
cd ~/memory-game-db && docker compose pull && docker compose up -d
```

Cuando termines, repite los pasos 1-3 para quitarlo otra vez.

## 7. Operación: consultas, respaldos y mantenimiento

Todos los comandos se ejecutan **en la VM**, en `~/memory-game-db`.

| Tarea | Comando |
|---|---|
| Estado y logs | `docker compose ps` · `docker compose logs -f db` |
| Consola SQL (admin) | `docker compose exec -u postgres db psql -d memory_game` |
| Ver el Top 10 de un nivel | `docker compose exec -u postgres db psql -d memory_game -c "SELECT player_name, score, moves, duration_s FROM scores WHERE level='dificil' ORDER BY score DESC, created_at LIMIT 10"` |
| Reiniciar PostgreSQL | `docker compose restart db` |
| Vaciar el Top 10 de un nivel | `docker compose exec -u postgres db psql -d memory_game -c "DELETE FROM scores WHERE level='facil'"` |
| Espacio del disco de datos | `df -h /datadisk` · `sudo du -sh /datadisk/postgres/data` |

### Respaldos con `pg_dump`

```bash
# Respaldo manual (formato custom, comprimido)
docker compose exec -T -u postgres db pg_dump -Fc memory_game > /datadisk/backups/memory_game_$(date +%F).dump

# Respaldo diario a las 03:00, se conservan 14 días (crontab -e)
0 3 * * * cd ~/memory-game-db && docker compose exec -T -u postgres db pg_dump -Fc memory_game > /datadisk/backups/memory_game_$(date +\%F).dump && find /datadisk/backups -name '*.dump' -mtime +14 -delete

# Restaurar (reemplaza los datos actuales de la BD)
docker compose exec -T -u postgres db pg_restore --clean --if-exists -d memory_game < /datadisk/backups/memory_game_AAAA-MM-DD.dump
```

> Los respaldos quedan en el **mismo disco** que la BD: protegen contra errores humanos, no contra perder el disco. Para lo segundo, usa un *snapshot* del disco (`az snapshot create --source AJS-CO-EU2-DATADISK-01 …`) o Azure Backup (costo adicional).

### Cambiar la contraseña de `memory_app`

```bash
# En la VM
docker compose exec -u postgres db psql -c "\password memory_app"
# En WSL, con la contraseña nueva
export MEMORY_GAME_DB_PASSWORD='...'; ./scripts/deploy.sh
```

## 8. Solución de problemas

| Síntoma | Causa | Solución |
|---|---|---|
| `/healthz?deep=1` → `{"db":"not_configured"}` | La app no tiene `PGHOST` | Revisa los app settings: `az webapp config appsettings list -g AJS-CO-EU2-RG-01 -n ajs-co-eu2-app-02 -o table` |
| `/healthz?deep=1` → 503 `{"db":"error"}` | La app no llega a la BD o la conexión falla | Mira `az webapp log tail -g AJS-CO-EU2-RG-01 -n ajs-co-eu2-app-02` y sigue las filas siguientes |
| Log: `timeout` / `ECONNREFUSED` | PostgreSQL apagado, NSG o VNet Integration | En la VM: `docker compose ps` y `sudo ss -ltnp \| grep 5432`. En Azure: `az webapp vnet-integration list -g AJS-CO-EU2-RG-01 -n ajs-co-eu2-app-02` |
| Log: `no pg_hba.conf entry for host "x.x.x.x"` | La conexión llega desde una IP fuera de `10.10.11.0/24` o sin TLS | Comprueba la VNet Integration y que `pg_hba.conf` tenga el rango de `appSubnet01Prefix` |
| Log: `password authentication failed for user "memory_app"` | La contraseña de `deploy.sh` no coincide con la de `init.sql` | Cámbiala ([sección 7](#cambiar-la-contraseña-de-memory_app)) y redespliega con la misma |
| Log: `self-signed certificate` / `unable to verify` / `IP: 10.10.12.10 is not in the cert's list` | `PG_CA_CERT_B64` vacío, desactualizado o certificado sin SAN de IP | Repite los pasos 5.11 y 5.15. Comprueba `openssl x509 -noout -ext subjectAltName` |
| Aviso en el log: `TLS sin verificar el certificado` | `MEMORY_GAME_DB_CA_CERT` no estaba definida en el último `deploy.sh` | Exporta la variable (paso 5.15) y redespliega |
| `docker compose up`: `could not load server certificate` / `private key file has group or world access` | Permisos de `server.key` | `sudo chown 999:999 …/server.key && sudo chmod 600 …/server.key` |
| Tras reiniciar la VM, PostgreSQL no arranca o `/datadisk` está vacío | El disco no se montó | `df -h /datadisk`, `sudo mount -a`, revisa la línea de `/etc/fstab` (UUID) |
| `apt` / `docker pull` cuelgan en la VM | No hay NAT Gateway (o se quitó) | Normal sin NAT: [sección 6](#volver-a-activarlo-mantenimiento) |
| La VM va lenta o PostgreSQL se reinicia (*OOM killer* en `dmesg`) | Falta de RAM (sobre todo si bajaste a `F1als_v7`) | Baja `PG_SHARED_BUFFERS` en `.env` o sube a `Standard_D2as_v7` (8 GiB) |
| `deploy.sh` falla al actualizar `SNET-03` (subnet en uso / delegación no permitida) | Había NICs u otros recursos en `SNET-03` antes de delegarla | `SNET-03` debe estar vacía para delegarla a App Service: mueve o borra esos recursos |
| `InvalidTemplateDeployment` → `SkuNotAvailable: The requested VM size … is currently not available in location 'eastus2'` | La suscripción tiene **restringido** ese tamaño (`NotAvailableForSubscription`), o no hay capacidad en esa zona. Así pasó el 3/12/2026 con `Standard_B2als_v2`: la serie B completa está bloqueada para la suscripción Sponsorship. Al fallar en la validación previa, **no se crea ni se modifica nada** | 1. Ver las restricciones: `az vm list-skus -l eastus2 --zone --size <tamaño> --query "[].{n:name, r:restrictions[].reasonCode}" -o table`. 2. Elegir uno sin restricciones ([sección 3](#3-tamaño-de-vm-recomendado)) en `dbVmSize`, con el `dbDiskControllerType` que corresponda (v6/v7 → `NVMe`; B/v5 → `SCSI`), o cambiar `dbZone`. 3. `./scripts/validate.sh` y luego `deploy.sh` |
| `deploy-app.sh memory-game`: `La app 'memory-game' no tiene Web App en los outputs` | El último `deploy.sh` es anterior a este cambio | Ejecuta `./scripts/deploy.sh` para que exista el output `webApps` |
| El juego dice «La partida caducó» | La app se reinició (las partidas viven en memoria) o se superó el tiempo máximo | Empezar otra partida. Ver la [sección 9](#9-limitaciones-y-mejoras-posibles) |

## 9. Limitaciones y mejoras posibles

- **Partidas en memoria:** funciona con **una instancia** del plan (capacity 1). Si escalas a varias, una partida podría llegar a otra instancia. En ese caso habría que guardar las partidas en PostgreSQL o activar *ARR affinity* (ya viene activado por defecto en App Service).
- **Alta disponibilidad:** una sola VM es un único punto de falla, pero suficiente para un laboratorio. Para producción: **Azure Database for PostgreSQL – Flexible Server** con Private Endpoint (alta disponibilidad, respaldos y parches administrados).
- **Secretos:** las contraseñas viven en app settings cifrados. El siguiente paso sería Key Vault con *Key Vault references* y Managed Identity.
- **Certificado autofirmado:** es válido porque se fija explícitamente en la app (*pinning*). Con varias BDs convendría una CA interna.
- **Respaldos fuera del disco:** *snapshots* programados del `DATADISK-01` o Azure Backup.
