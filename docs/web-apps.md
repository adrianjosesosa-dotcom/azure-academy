# Guía de despliegue de las web-apps (Azure App Service)

Cómo funciona el App Service del proyecto y cómo publicar las aplicaciones Node.js de la carpeta [web-apps/](../web-apps/).

> ← Volver al [README principal](../README.md)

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
| **Web App** | `ajs-co-eu2-app-01` | La **aplicación**. Corre dentro del plan como un contenedor Linux con la imagen oficial de Node 22. Un plan puede alojar varias Web Apps. | El proceso |
| **Front-end** | (administrado por Azure) | Balanceador y terminador TLS. Recibe `https://ajs-co-eu2-app-01.azurewebsites.net` y reenvía la petición al contenedor por HTTP interno, en el puerto `PORT` (8080). | nginx + certificado |
| **Kudu / SCM** | `ajs-co-eu2-app-01.scm.azurewebsites.net` | Endpoint de despliegue. Recibe el `.zip` con el código, ejecuta `npm install` si hace falta (Oryx) y reinicia la app. | El CI interno |

Ambos recursos se definen en Bicep:
- [modules/app-service-plan/](../modules/app-service-plan/) crea el plan.
- [modules/web-app/](../modules/web-app/) crea la Web App.
- [main.bicep](../main.bicep) los llama en las secciones 8 y 9. El monitoreo (Log Analytics + Application Insights) se explica en [monitoring.md](monitoring.md).

## 2. ¿Qué red usa?

**La app no usa ninguna de tus redes. Corre en una red propia de Azure.**

En los planes Basic, Standard y Premium, App Service es *multi-tenant*: la app se ejecuta en una **scale unit** (o "stamp") de la región `eastus2`, que Azure administra y comparte entre clientes.

| Tráfico | Por dónde va |
|---|---|
| **Entrada** | IPs públicas compartidas del front-end del stamp. Tu app se distingue por el hostname `ajs-co-eu2-app-01.azurewebsites.net`. |
| **Salida** (si la app llama a una API externa) | Un conjunto de IPs públicas del stamp. Se consultan con `az webapp show --query outboundIpAddresses`. |
| **Tu VNet** `AJS-CO-EU2-VNET-01` | **No interviene.** La app no alcanza las VMs de `SNET-03`/`SNET-04`, ellas no la ven por IP privada y los NSG no se le aplican. |

El Resource Group solo **agrupa** los recursos, no los conecta en red.

Opciones para conectarla con la VNet (ninguna está desplegada):

| Opción | Qué haría | Cuándo usarla |
|---|---|---|
| VNet integration | La app **sale** hacia la VNet por una subnet delegada | Si la app tuviera que llamar a una BD o API privada |
| Private Endpoint | La app **entra** por una IP privada de la VNet y deja de ser pública | Si la app tuviera que ser solo interna |
| App Service Environment (ASE) | El plan entero vive dentro de tu subnet | Aislamiento total (costo alto) |

## 3. Diagrama

![Diagrama de App Service](app-service.svg)

| # | Flujo |
|---|---|
| 1 | El cliente abre `https://ajs-co-eu2-app-01.azurewebsites.net` y llega al front-end de App Service. |
| 2 | El front-end termina TLS y reenvía la petición por HTTP interno al proceso Node en `PORT=8080`. |
| D | El desarrollador ejecuta `./scripts/deploy-app.sh countdown`. El script sube el zip a Kudu, que publica el código y reinicia la app. |

## 4. Cómo se consume (solo HTTPS)

1. El cliente resuelve `ajs-co-eu2-app-01.azurewebsites.net` en el DNS público de Azure y abre una conexión **HTTPS 443**.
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

Además, `server.js` agrega cabeceras `Content-Security-Policy`, `Strict-Transport-Security`, `X-Content-Type-Options`, `X-Frame-Options` y `Referrer-Policy`.

## 5. Estructura de `web-apps/` y requisitos de cada app

Cada aplicación vive en su propia carpeta:

```
web-apps/
└── countdown/            # cuenta regresiva para Año Nuevo
    ├── package.json
    ├── server.js
    ├── README.md
    └── public/
        ├── index.html
        ├── styles.css
        ├── app.js
        └── favicon.svg
```

Requisitos para que una app funcione en App Service Linux con Node:

| Requisito | Por qué | En `countdown` |
|---|---|---|
| `package.json` con script `"start"` | App Service arranca la app con `npm start` | `"start": "node server.js"` |
| Escuchar en `process.env.PORT` | El front-end reenvía a ese puerto (8080). Si la app escucha en otro, el resultado es un 503 | `Number(process.env.PORT) \|\| 8080` |
| `"engines": { "node": ">=22" }` | Documenta la versión, que coincide con `NODE\|22-lts` | ✅ |
| Sin estado en el disco local | Las instancias se reinician y escalan; lo escrito en disco se puede perder | Solo sirve archivos estáticos |
| `GET /healthz` (recomendado) | Permite verificar el despliegue y configurar el health check | `{"status":"ok"}` |
| Manejar `SIGTERM` (recomendado) | Azure lo envía al reiniciar o escalar | `server.close()` |

## 6. Probar en local

Desde WSL, con Node 22:

```bash
cd ~/azure/azure-academy/web-apps/countdown
PORT=8080 npm start
```

```bash
# En otra terminal
curl -s localhost:8080/healthz            # {"status":"ok"}
curl -sI localhost:8080/ | head -n 5      # HTTP/1.1 200 OK + cabeceras de seguridad
```

- La app se ve en `http://localhost:8080`.
- Con `http://localhost:8080/?demo=10` se simula que faltan 10 segundos, para ver la celebración con confeti.

## 7. Desplegar paso a paso

> ⚠️ `deploy.sh` y `deploy-app.sh` modifican recursos en Azure. Los ejecuta **una persona**, no un agente automático.

### 7.1 Requisito previo: la infraestructura

La Web App debe existir. Si todavía no la has creado, despliega la infraestructura como indica el [README](../README.md#despliegue-paso-a-paso):

```bash
cd ~/azure/azure-academy
az login
export ALLOWED_SSH_IP="$(curl -s https://api.ipify.org)/32"
./scripts/whatif.sh dev     # deben aparecer con + AJS-CO-EU2-ASP-01 y ajs-co-eu2-app-01
./scripts/deploy.sh dev
```

Al terminar, los outputs muestran `webAppName` y `webAppUrl`. Si abres la URL antes de publicar código, verás la página por defecto de App Service.

### 7.2 Publicar la app con el script

```bash
./scripts/deploy-app.sh countdown dev
```

Qué hace [scripts/deploy-app.sh](../scripts/deploy-app.sh):

| Paso | Detalle |
|---|---|
| 1 | Comprueba que existe `web-apps/<app>/package.json` y que `zip` está instalado (`sudo apt-get install -y zip`) |
| 2 | Lee `resourceGroupName`, `webAppName` y `webAppUrl` de los outputs del despliegue `azcourse-<ambiente>` |
| 3 | Crea un zip de `web-apps/<app>` (sin `node_modules`, `.env*` ni `*.log`) en un directorio temporal |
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
```

Después, abre la URL en el navegador: debe aparecer la cuenta regresiva.

## 8. Agregar una app nueva

1. Crea `web-apps/<nueva>/` con un `package.json` que tenga `"start"` y un servidor que escuche en `PORT` (ver la [sección 5](#5-estructura-de-web-apps-y-requisitos-de-cada-app)).
2. Pruébala en local (`PORT=8080 npm start`).
3. Elige dónde publicarla:

| Opción | Cómo | Costo |
|---|---|---|
| **Misma Web App** | `./scripts/deploy-app.sh <nueva> dev`. **Reemplaza** la app anterior, porque una Web App solo ejecuta una app a la vez | Sin costo extra |
| **Otra Web App en el mismo plan** | En [main.bicep](../main.bicep), duplica el módulo `webApp` con `name: toLower('${namePrefix}-APP-02')` y sus outputs, y vuelve a ejecutar `deploy.sh`. Para publicar, `az webapp deploy` contra `-n ajs-co-eu2-app-02` | Sin costo extra: comparten el plan B1, y su CPU/RAM |

## 9. Operación

> Logs centralizados, Application Insights y consultas KQL: ver la [guía de monitoreo](monitoring.md).

```bash
RG=AJS-CO-EU2-RG-01
APP=ajs-co-eu2-app-01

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
| `deploy-app.sh` dice `No se encontró la Web App` | El despliegue `azcourse-dev` no existe o terminó en `Failed` | Ejecuta `./scripts/deploy.sh dev` y revisa sus operaciones fallidas |
| `az webapp deploy` da **401/403** o `AADSTS50078` | La sesión de Azure CLI caducó (las contraseñas de publicación están deshabilitadas a propósito) | `az login` |
| `zip: command not found` | Falta el paquete `zip` en WSL | `sudo apt-get install -y zip` |
| Los cambios no se ven | Caché del navegador o la app no se reinició | Recarga forzada (Ctrl+F5) o `az webapp restart` |
| `deploy.sh` falla con `F1` y `alwaysOn` | El SKU F1 no soporta Always On | Usa `B1` o superior |

## 11. Costos

| Recurso | Costo aproximado |
|---|---|
| App Service Plan B1 Linux | ~13 USD/mes. **Se cobra 24/7**, haya o no tráfico |
| Web App, certificado `*.azurewebsites.net`, Kudu | Incluidos en el plan |

- `az webapp stop` detiene la app, pero **el plan sigue cobrando**.
- Para dejar de pagar, borra el plan y la Web App, o todo el ambiente con `./scripts/destroy.sh dev`.
- Para pruebas sin costo, `appServicePlanSku = 'F1'`, aunque F1 no soporta Always On (habría que quitarlo del módulo `web-app`) y tiene 60 min de CPU/día.

## 12. Oportunidades de mejora

### Desplegar varias web-apps al mismo tiempo

**Situación actual.** [deploy-app.sh](../scripts/deploy-app.sh) ya sirve para cualquier app de `web-apps/`: el primer argumento elige la carpeta. Por ejemplo, `./scripts/deploy-app.sh api dev` empaqueta `web-apps/api/`.

El **destino**, en cambio, es siempre el mismo: el script toma el nombre de la Web App del output `webAppName`, que hoy es solo `ajs-co-eu2-app-01`. Como una Web App ejecuta una sola app a la vez, publicar `api` **reemplaza** a `countdown`.

**Mejora propuesta.** Crear una Web App por aplicación, todas en el mismo plan B1. No tiene costo extra; las Web Apps comparten la CPU y la RAM del plan.

| # | Cambio | Dónde |
|---|---|---|
| 1 | Crear una Web App por app (por ejemplo, `ajs-co-eu2-app-01` para countdown y `ajs-co-eu2-app-02` para la siguiente). Lo ideal es un bucle `for` sobre una lista de apps, para no duplicar el módulo `webApp` | [main.bicep](../main.bicep), [dev.bicepparam](../environments/dev.bicepparam) |
| 2 | Que el script elija la Web App de destino según la app | [deploy-app.sh](../scripts/deploy-app.sh) |

El punto 2 se puede resolver de dos formas:

| Opción | Cómo | Ventaja | Desventaja |
|---|---|---|---|
| A. Tercer argumento | `./scripts/deploy-app.sh api dev ajs-co-eu2-app-02` | Cambio mínimo en el script | Hay que recordar qué Web App corresponde a cada app |
| B. Mapa en los outputs | `main.bicep` devuelve `webApps: { countdown: 'ajs-co-eu2-app-01', api: 'ajs-co-eu2-app-02' }` y el script busca la app en ese mapa | La plantilla es la única fuente de verdad y el comando no cambia | Requiere el bucle en Bicep y un output de tipo objeto |
