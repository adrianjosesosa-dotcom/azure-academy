# Guía de despliegue de las web-apps (Azure App Service)

Cómo funciona el App Service del proyecto y cómo publicar las aplicaciones Node.js de la carpeta [web-apps/](../web-apps/): `countdown` en `ajs-co-eu2-app-01` y `memory-game` en `ajs-co-eu2-app-02`.

> ← Volver al [README principal](../README.md) · Juego de memoria y su base de datos: [memory-game.md](memory-game.md)

## Índice
1. [Qué es App Service](#1-qué-es-app-service)
2. [¿Qué red usa?](#2-qué-red-usa)
3. [Diagrama](#3-diagrama)
4. [Cómo se consume (solo HTTPS)](#4-cómo-se-consume-solo-https)
5. [Estructura de web-apps/ y requisitos de cada app](#5-estructura-de-web-apps-y-requisitos-de-cada-app)
6. [Probar en local](#6-probar-en-local)
7. [Desplegar paso a paso](#7-desplegar-paso-a-paso)
8. [Agregar una app nueva](#8-agregar-una-app-nueva)
9. [Operación](#9-operación)
10. [Solución de problemas](#10-solución-de-problemas)
11. [Costos](#11-costos)
12. [Oportunidades de mejora](#12-oportunidades-de-mejora)

---

## 1. Qué es App Service

App Service es la plataforma de Azure para ejecutar aplicaciones web **sin administrar máquinas virtuales**: Azure se encarga del SO, los parches, el balanceo, el certificado TLS y el reinicio de la app.

| Pieza | Recurso del proyecto | Qué es | Analogía |
|---|---|---|---|
| **App Service Plan** | `AJS-CO-EU2-ASP-01` | Las **máquinas** que Azure administra: CPU/RAM (B1 = 1 vCPU, 1.75 GB), SO Linux y número de instancias. **Es lo que se paga**, haya apps o no. | El servidor |
| **Web Apps** | `ajs-co-eu2-app-01` (countdown) · `ajs-co-eu2-app-02` (memory-game) | Las **aplicaciones**. Cada una corre dentro del plan como un contenedor Linux con la imagen oficial de Node 22. Las dos comparten la CPU y la RAM del plan, sin costo extra. | Los procesos |
| **Front-end** | (administrado por Azure) | Balanceador y terminador TLS. Recibe `https://<web-app>.azurewebsites.net` y reenvía la petición al contenedor de esa app por HTTP interno, en el puerto `PORT` (8080). | nginx + certificado |
| **Kudu / SCM** | `<web-app>.scm.azurewebsites.net` | Endpoint de despliegue de cada Web App. Recibe el `.zip` con el código, ejecuta `npm install` si hace falta (Oryx) y reinicia la app. | El CI interno |

| Web App | App | Estado en Azure | Red |
|---|---|---|---|
| `ajs-co-eu2-app-01` | [countdown](../web-apps/countdown/) | ✅ Desplegada | Solo red de Azure |
| `ajs-co-eu2-app-02` | [memory-game](../web-apps/memory-game/) | ⏳ Pendiente de `deploy.sh` ([guía](memory-game.md)) | Red de Azure + **VNet Integration** en `SNET-03` |

Los recursos se definen en Bicep:
- [modules/app-service-plan/](../modules/app-service-plan/) crea el plan.
- [modules/web-app/](../modules/web-app/) crea cada Web App. La VNet Integration es opcional (`vnetSubnetId`).
- [main.bicep](../main.bicep) los llama en las secciones 10, 11 (countdown) y 12 (memory-game). El monitoreo (Log Analytics + Application Insights) se explica en [monitoring.md](monitoring.md).

## 2. ¿Qué red usa?

**Las dos apps corren en una red propia de Azure. Solo `app-02` además *sale* hacia tu VNet.**

En los planes Basic, Standard y Premium, App Service es *multi-tenant*: las apps se ejecutan en una **scale unit** (o "stamp") de la región `eastus2`, que Azure administra y comparte entre clientes.

| Tráfico | `app-01` (countdown) | `app-02` (memory-game) |
|---|---|---|
| **Entrada** | IPs públicas compartidas del front-end. Se distingue por el hostname `ajs-co-eu2-app-01.azurewebsites.net` | Igual, con `ajs-co-eu2-app-02.azurewebsites.net`. La entrada sigue siendo **pública** |
| **Salida a Internet** | IPs públicas del stamp (`az webapp show --query outboundIpAddresses`) | Igual: `vnetRouteAllEnabled = false`, así que Internet no pasa por la VNet ni por el NAT |
| **Salida a IPs privadas** (`10.x`, `172.16-31.x`, `192.168.x`) | **No hay ruta.** No alcanza las VMs privadas | Entra a la VNet por **`SNET-03`** (VNet Integration) con una IP `10.10.11.x` y llega a PostgreSQL en `10.10.12.10:5432` |
| **NSG que le aplican** | Ninguno | `NSG-02` a su salida en `SNET-03`. `NSG-03` filtra lo que llega a la VM de la BD |

El Resource Group solo **agrupa** los recursos, no los conecta en red.

Opciones para conectar una app con la VNet:

| Opción | Qué hace | En el proyecto |
|---|---|---|
| **VNet Integration** | La app **sale** hacia la VNet por una subnet delegada a `Microsoft.Web/serverFarms` | ✅ `app-02` → `SNET-03` (para llegar a PostgreSQL). Todas las apps del plan que la usen deben usar la misma subnet |
| Private Endpoint | La app **entra** por una IP privada de la VNet y deja de ser pública | No se usa (el juego debe ser público) |
| App Service Environment (ASE) | El plan entero vive dentro de tu subnet | No se usa (costo alto) |

## 3. Diagrama

![Diagrama de App Service](app-service.svg)

| # | Flujo |
|---|---|
| 1 | El cliente abre `https://ajs-co-eu2-app-01.azurewebsites.net` o `https://ajs-co-eu2-app-02.azurewebsites.net` y llega al front-end de App Service. |
| 2 | El front-end termina TLS y reenvía la petición por HTTP interno al proceso Node de esa Web App, en `PORT=8080`. |
| 3 | Solo `app-02`: consulta y guarda el Top 10 en PostgreSQL (`10.10.12.10:5432`) saliendo por `SNET-03`, con TLS verificado. |
| D | El desarrollador ejecuta `./scripts/deploy-app.sh countdown` o `memory-game`. El script busca la Web App de esa app en el output `webApps`, sube el zip a su Kudu y la app se reinicia. |

## 4. Cómo se consume (solo HTTPS)

1. El cliente resuelve `<web-app>.azurewebsites.net` en el DNS público de Azure y abre una conexión **HTTPS 443**.
2. El front-end presenta el certificado `*.azurewebsites.net`, que es gratuito y lo renueva Azure.
3. La petición llega al contenedor, la responde `server.js` y la respuesta vuelve cifrada al cliente.

Configuración de seguridad (en [modules/web-app/main.bicep](../modules/web-app/main.bicep)):

| Configuración | Efecto |
|---|---|
| `httpsOnly: true` | `http://…` responde **301** a `https://…` |
| `minTlsVersion: '1.2'` | Rechaza TLS 1.0 y 1.1 |
| `ftpsState: 'Disabled'` | Sin acceso FTP/FTPS |
| `basicPublishingCredentialsPolicies` `ftp`/`scm` con `allow: false` | Sin usuario/contraseña de publicación: solo se despliega con **Entra ID** (`az login`) |
| Puerto 8080 | Es **interno**. Desde Internet solo existen 80 (que redirige) y 443 |

Además, las dos apps agregan cabeceras `Content-Security-Policy`, `Strict-Transport-Security`, `X-Content-Type-Options`, `X-Frame-Options` y `Referrer-Policy`. countdown lo hace en `server.js` y memory-game con `helmet`.

## 5. Estructura de `web-apps/` y requisitos de cada app

Cada aplicación vive en su propia carpeta:

```
web-apps/
├── countdown/            # cuenta regresiva para Año Nuevo (sin dependencias)  → app-01
│   ├── package.json      # "start": "node server.js"
│   ├── server.js
│   ├── README.md
│   └── public/           # index.html, styles.css, app.js, favicon.svg
└── memory-game/          # juego de memoria con Top 10 en PostgreSQL          → app-02
    ├── package.json      # "start": "node src/server.js" · express, helmet, express-rate-limit, pg
    ├── src/              # servidor, API, motor del juego, acceso a la BD
    ├── public/           # interfaz del juego
    ├── test/             # node:test (no se sube a App Service)
    ├── db/               # archivos para la VM de PostgreSQL (no se suben a App Service)
    └── README.md
```

Requisitos para que una app funcione en App Service Linux con Node:

| Requisito | Por qué | En `countdown` | En `memory-game` |
|---|---|---|---|
| `package.json` con script `"start"` | App Service arranca la app con `npm start` | `"start": "node server.js"` | `"start": "node src/server.js"` |
| Escuchar en `process.env.PORT` | El front-end reenvía a ese puerto (8080). Si la app escucha en otro, el resultado es un 503 | ✅ | ✅ (`src/config.js`) |
| `"engines": { "node": ">=22" }` | Documenta la versión, que coincide con `NODE\|22-lts` | ✅ | ✅ |
| Sin estado en el disco local | Las instancias se reinician y escalan; lo escrito en disco se puede perder | Solo archivos estáticos | Top 10 en PostgreSQL; partidas en memoria (1 instancia) |
| `GET /healthz` (recomendado) | Permite verificar el despliegue y configurar el health check | `{"status":"ok"}` | `{"status":"ok"}` · `?deep=1` comprueba la BD |
| Manejar `SIGTERM` (recomendado) | Azure lo envía al reiniciar o escalar | `server.close()` | `server.close()` + cierre del pool de PostgreSQL |

## 6. Probar en local

Desde WSL, con Node 22:

```bash
# countdown
cd ~/azure/azure-academy/web-apps/countdown
PORT=8080 npm start
# en otra terminal
curl -s localhost:8080/healthz            # {"status":"ok"}
curl -sI localhost:8080/ | head -n 5      # HTTP/1.1 200 OK + cabeceras de seguridad
```

- La app se ve en `http://localhost:8080`.
- Con `http://localhost:8080/?demo=10` se simula que faltan 10 segundos, para ver la celebración con confeti.

```bash
# memory-game (juego + PostgreSQL 16 con Docker)
cd ~/azure/azure-academy/web-apps/memory-game
npm install && npm test
docker compose -f docker-compose.dev.yml up      # http://localhost:8080
docker compose -f docker-compose.dev.yml down -v
```

## 7. Desplegar paso a paso

> ⚠️ `deploy.sh` y `deploy-app.sh` modifican recursos en Azure. Los ejecuta **una persona**, no un agente automático.

### 7.1 Requisito previo: la infraestructura

La Web App debe existir. Si todavía no la has creado, despliega la infraestructura como indica el [README](../README.md#despliegue-paso-a-paso):

```bash
cd ~/azure/azure-academy
az login
export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"
export MEMORY_GAME_DB_PASSWORD="..."   # obligatoria desde que existe memory-game
./scripts/whatif.sh dev     # desde cero: + ASP-01, app-01 y app-02 (y el resto del ambiente)
./scripts/deploy.sh dev
```

Al terminar, los outputs muestran `webApps` (nombre y URL de cada Web App), `webAppUrl` y `memoryGameUrl`. Si abres una URL antes de publicar código, verás la página por defecto de App Service.

### 7.2 Publicar una app con el script

```bash
./scripts/deploy-app.sh countdown dev       # → ajs-co-eu2-app-01
./scripts/deploy-app.sh memory-game dev     # → ajs-co-eu2-app-02 (antes: BD lista, ver memory-game.md §5)
```

Qué hace [scripts/deploy-app.sh](../scripts/deploy-app.sh):

| Paso | Detalle |
|---|---|
| 1 | Comprueba que existe `web-apps/<app>/package.json` y que `zip` está instalado (`sudo apt-get install -y zip`) |
| 2 | Lee `resourceGroupName` y busca la app en el output **`webApps`** del despliegue `azcourse-<ambiente>`: `countdown` → `ajs-co-eu2-app-01`, `memory-game` → `ajs-co-eu2-app-02`. Si la app no está en el mapa, falla y lista las disponibles |
| 3 | Crea un zip de `web-apps/<app>` (sin `node_modules`, `.env*`, `*.log`, `test/`, `db/` ni archivos de Docker) en un directorio temporal |
| 4 | Pregunta **`Are you sure you want to deploy ...? (y/n)`** |
| 5 | Ejecuta `az webapp deploy --type zip`: Kudu publica el código, ejecuta `npm install` si hay dependencias y reinicia la app |
| 6 | Imprime la URL y el comando del health check |

### 7.3 Alternativa manual

```bash
RG=AJS-CO-EU2-RG-01
APP=ajs-co-eu2-app-01

cd web-apps/countdown
zip -r /tmp/countdown.zip . -x "node_modules/*"
cd -
az webapp deploy -g "$RG" -n "$APP" --src-path /tmp/countdown.zip --type zip
```

### 7.4 Verificar

```bash
URL=$(az deployment sub show --name azcourse-dev --query properties.outputs.webAppUrl.value -o tsv)

curl -sI "${URL/https/http}" | head -n 3     # HTTP/1.1 301 → Location: https://...
curl -sI "$URL" | head -n 1                   # HTTP/2 200
curl -s  "$URL/healthz"                       # {"status":"ok"}

# memory-game
GAME=$(az deployment sub show --name azcourse-dev --query properties.outputs.memoryGameUrl.value -o tsv)
curl -s "$GAME/healthz?deep=1"                # {"status":"ok","db":"ok"}  (la app llega a PostgreSQL)
```

Después, abre las URLs en el navegador: debe aparecer la cuenta regresiva y, en la otra, el juego.

## 8. Agregar una app nueva

1. Crea `web-apps/<nueva>/` con un `package.json` que tenga `"start"` y un servidor que escuche en `PORT` (ver la [sección 5](#5-estructura-de-web-apps-y-requisitos-de-cada-app)).
2. Pruébala en local (`PORT=8080 npm start`).
3. Elige dónde publicarla:

| Opción | Cómo | Costo |
|---|---|---|
| **Otra Web App en el mismo plan** (recomendado) | En [main.bicep](../main.bicep), agrega un módulo `web-app` con `name: toLower('${namePrefix}-APP-03')` (como `memoryGameApp`) y una entrada `'<nueva>': { name, url }` en el output `webApps`. Ejecuta `deploy.sh` y después `./scripts/deploy-app.sh <nueva> dev` | Sin costo extra: comparten el plan B1, y su CPU/RAM |
| **Reutilizar una Web App existente** | Cambia en el output `webApps` a qué Web App apunta la app. **Reemplaza** la app anterior, porque una Web App solo ejecuta una app a la vez | Sin costo extra |

## 9. Operación

> Logs centralizados, Application Insights y consultas KQL: ver la [guía de monitoreo](monitoring.md).

```bash
RG=AJS-CO-EU2-RG-01
APP=ajs-co-eu2-app-01        # countdown · usa ajs-co-eu2-app-02 para el juego

# Las dos Web Apps de un vistazo
az webapp list -g "$RG" --query "[].{app:name, estado:state, host:defaultHostName, vnet:virtualNetworkSubnetId}" -o table

# VNet Integration (solo app-02)
az webapp vnet-integration list -g "$RG" -n ajs-co-eu2-app-02 -o table

# Estado, hostname e IPs de salida
az webapp show -g "$RG" -n "$APP" \
  --query "{estado:state, host:defaultHostName, runtime:siteConfig.linuxFxVersion, ipsSalida:outboundIpAddresses}" -o yaml

# Logs en vivo (console.log de server.js)
az webapp log config -g "$RG" -n "$APP" --docker-container-logging filesystem
az webapp log tail   -g "$RG" -n "$APP"

# Reiniciar / abrir en el navegador
az webapp restart -g "$RG" -n "$APP"
az webapp browse  -g "$RG" -n "$APP"

# Historial de despliegues
az webapp log deployment list -g "$RG" -n "$APP" -o table

# Plan: SKU e instancias
az appservice plan show -g "$RG" -n AJS-CO-EU2-ASP-01 --query "{sku:sku.name, instancias:sku.capacity, linux:reserved}" -o yaml
```

## 10. Solución de problemas

| Síntoma | Causa | Solución |
|---|---|---|
| `deploy.sh` falla con `Conflict` / `SiteAlreadyExists` / "hostname already exists" | El nombre `ajs-co-eu2-app-01` es un DNS **global** y ya lo usa otra persona | Descomenta `param webAppName = '<nombre-unico>'` en [dev.bicepparam](../environments/dev.bicepparam) y vuelve a desplegar |
| Página "Application Error" o **503** | La app no arranca o no escucha en `PORT` | Revisa `az webapp log tail` y asegúrate de usar `process.env.PORT` |
| `npm ERR! missing script: start` en los logs | Falta `"start"` en `package.json` | Agrégalo (`"start": "node server.js"`) |
| `deploy-app.sh` dice `No se encontró el despliegue` | El despliegue `azcourse-dev` no existe o terminó en `Failed` | Ejecuta `./scripts/deploy.sh dev` y revisa sus operaciones fallidas |
| `deploy-app.sh` dice `La app '<app>' no tiene Web App en los outputs` | La app no está en el output `webApps`, o el último `deploy.sh` es anterior a memory-game | Ejecuta `./scripts/deploy.sh dev`. Para una app nueva, agrégala en `webApps` ([sección 8](#8-agregar-una-app-nueva)) |
| memory-game: `/healthz?deep=1` devuelve `503` o `not_configured` | La app no llega a PostgreSQL | Ver [memory-game.md §8](memory-game.md#8-solución-de-problemas) |
| `az webapp deploy` da **401/403** o `AADSTS50078` | La sesión de Azure CLI caducó (las contraseñas de publicación están deshabilitadas a propósito) | `az login` |
| `zip: command not found` | Falta el paquete `zip` en WSL | `sudo apt-get install -y zip` |
| Los cambios no se ven | Caché del navegador o la app no se reinició | Recarga forzada (Ctrl+F5) o `az webapp restart` |
| `deploy.sh` falla con `F1` y `alwaysOn` | El SKU F1 no soporta Always On | Usa `B1` o superior |

## 11. Costos

| Recurso | Costo aproximado |
|---|---|
| App Service Plan B1 Linux | ~13 USD/mes. **Se cobra 24/7**, haya o no tráfico |
| Las dos Web Apps, certificado `*.azurewebsites.net`, Kudu, VNet Integration | Incluidos en el plan |
| VM de PostgreSQL y NAT Gateway del juego | Aparte: ver [memory-game.md §2](memory-game.md#2-recursos-creados-y-costos) |

- `az webapp stop` detiene la app, pero **el plan sigue cobrando**.
- Para dejar de pagar, borra el plan y la Web App, o todo el ambiente con `./scripts/destroy.sh dev`.
- Para pruebas sin costo, `appServicePlanSku = 'F1'`, aunque F1 no soporta Always On (habría que quitarlo del módulo `web-app`) y tiene 60 min de CPU/día.

## 12. Oportunidades de mejora

### Varias web-apps: ✅ implementado

Ya hay una Web App por aplicación en el mismo plan B1: `ajs-co-eu2-app-01` (countdown) y `ajs-co-eu2-app-02` ([memory-game](memory-game.md)). `main.bicep` devuelve el output `webApps` (`{ countdown: { name, url }, 'memory-game': { name, url } }`) y [deploy-app.sh](../scripts/deploy-app.sh) elige el destino según la app. La plantilla es la única fuente de verdad y el comando no cambia.

**Siguiente paso posible.** Si aparecen más apps con la misma configuración, conviene un bucle `for` sobre una lista de apps en Bicep para no repetir el módulo `web-app`.
