# Tarea 5 · Guía paso a paso (para ejecutar y entender)

> **Idea en una frase:** el servicio de pedidos guarda cada pedido junto con su evento en la
> base de datos. Un "relevo" publica ese evento en RabbitMQ y un **orquestador** coordina los
> pasos (reservar crédito → asignar vehículo → confirmar). Si algo falla, **deshace** los pasos
> anteriores. Nada se pierde ni se duplica, aunque se caiga un consumidor o un nodo.

---

## 0. Qué necesitas instalado

| Programa | Para qué | Cómo comprobarlo |
|---|---|---|
| **Docker Desktop** (con Docker Compose v2) | Levantar todo con un comando | `docker compose version` |
| **Git** | Subir el repo y la etiqueta | `git --version` |
| 8 GB de RAM libres (aprox.) | 3 nodos RabbitMQ + PostgreSQL + 5 servicios | — |

En **Windows** usa **PowerShell** con los scripts `.ps1`. En **Mac/Linux** (o Git Bash/WSL) usa los `.sh`.

---

## 1. Copiar los archivos a tu repositorio

1. Descomprime el zip.
2. Copia **todo el contenido** de la carpeta `tarea5-logiandes/` en la raíz de tu repo
   `logiandes-<apellido>`. Debe quedar así (junto a lo de las tareas 1 a 3):

```
logiandes-<apellido>/
├── docker-compose.yml          ← levanta todo
├── TAREA5-GUIA.md              ← esta guía
├── messaging/                  ← RabbitMQ como código (exigido por la tarea)
│   ├── definiciones.json       ← exchanges, colas de quórum, bindings, usuarios, políticas
│   ├── generar_definiciones.py ← genera el JSON anterior
│   ├── rabbitmq/rabbitmq.conf  ← clúster de 3 nodos + TLS
│   ├── tls/                    ← script que crea los certificados
│   ├── prometheus/             ← métricas + alerta de DLQ
│   └── k8s/                    ← (opcional) lo mismo para Kubernetes
├── services/                   ← código de los servicios (exigido por la tarea)
│   ├── comun/                  ← outbox, idempotencia, reintentos (compartido)
│   ├── pedidos/  orquestador/  facturacion/  rastreo/  notificaciones/
├── db/init.sql                 ← tablas
├── pruebas/                    ← carga, fallas y verificación (Paso 5)
└── docs/                       ← catálogo de eventos, ADR 0006, diagramas
```

> Si en la Tarea 3 ya tienes un `docker-compose.yml`, guarda el tuyo con otro nombre
> (por ejemplo `docker-compose.t3.yml`) o junta los servicios en uno solo.

---

## 2. Levantar todo

Abre una terminal **en la carpeta del repo** y ejecuta:

```bash
docker compose up -d --build
```

La primera vez tarda unos 2 o 3 minutos. Pasa esto, en orden:

1. `certificados` crea la CA y el certificado TLS (solo la primera vez).
2. `rabbitmq1` arranca; `rabbitmq2` y `rabbitmq3` arrancan después y **se unen al clúster**.
3. `rabbitmq-init` espera a los 3 nodos y **carga `definiciones.json`** (las 25 colas de quórum, etc.).
4. `postgres` crea las tablas con `db/init.sql`.
5. Arrancan los 5 servicios.

Comprueba que todo esté arriba:

```bash
docker compose ps
```

Debes ver `rabbitmq1/2/3` y `postgres` como **healthy**; `pedidos`, `orquestador`, `facturacion`,
`rastreo`, `notificaciones` y `prometheus` como **running**; y `certificados` y `rabbitmq-init`
como **exited (0)** (terminaron bien).

| Qué | Dónde | Usuario |
|---|---|---|
| Consola de RabbitMQ | http://localhost:15672 | admin / admin |
| Prometheus (alertas) | http://localhost:9090/alerts | — |
| API de pedidos | http://localhost:8080/pedidos | — |
| PostgreSQL | localhost:**5433** | logiandes / logiandes |

---

## 3. Probar un pedido a mano (camino feliz)

**Mac/Linux/Git Bash:**
```bash
curl -X POST http://localhost:8080/pedidos -H "Content-Type: application/json" \
  -d '{"cliente":"ana","origen":"Quito","destino":"Cuenca","peso_kg":500,"valor":1200}'
```
**PowerShell:**
```powershell
Invoke-RestMethod -Method Post -Uri http://localhost:8080/pedidos -ContentType "application/json" `
  -Body '{"cliente":"ana","origen":"Quito","destino":"Cuenca","peso_kg":500,"valor":1200}'
```

Te devuelve un `pedido_id`. Espera 1 o 2 segundos y consúltalo:
`http://localhost:8080/pedidos/<pedido_id>` → `"estado": "CONFIRMADO"`.

**Prueba la compensación** (no hay vehículo para más de 8000 kg): envía lo mismo con `"peso_kg": 9500`.
Consúltalo y verás `"estado": "CANCELADO"` con el motivo «No hay vehículo disponible…».

Para ver los pasos de la SAGA:
```bash
docker compose exec postgres psql -U logiandes -d logiandes -c \
  "SELECT saga_id, estado_anterior, estado_nuevo, evento, comando_enviado FROM orquestador.saga_historial ORDER BY id DESC LIMIT 10;"
```

---

## 4. Evidencias del clúster (Paso 1) para el informe

```bash
./pruebas/evidencias_cluster.sh > pruebas/resultados/evidencias-cluster.txt
```
(En PowerShell ejecuta los mismos comandos `docker compose exec rabbitmq1 ...` que trae el script.)

Toma además estas **capturas**:
- Consola → **Overview**: 3 nodos en verde.
- Consola → **Queues and Streams** (vhost `logiandes`): columna *Type* = `quorum`.
- Consola → **Admin → Users**: un usuario por servicio.
- Consola → **Connections**: la columna *TLS* en ✔ para los servicios.

---

## 5. Prueba de carga con fallas (Paso 5) ⭐ la parte más importante

Un solo script lo hace todo: carga de 50 pedidos/s durante 5 minutos (15 000 pedidos),
**detiene facturación 70 s**, **detiene el nodo rabbitmq2 60 s** y al final ejecuta la verificación.

**Mac/Linux/Git Bash:**
```bash
chmod +x pruebas/*.sh
./pruebas/prueba_fallas.sh
```
**PowerShell:**
```powershell
.\pruebas\prueba_fallas.ps1
```

Dura unos **9 minutos** (5 de carga + 3 de espera + verificación). Mientras corre, abre la consola
de RabbitMQ y **toma capturas** de:
- `q.facturacion` acumulando mensajes cuando facturación está detenida (y luego vaciándose).
- **Overview** con `rabbitmq2` en rojo, y luego otra vez en verde.

Al final verás la **Tabla 1** con la columna `resultado`. Todas las filas deben decir **OK**
(la fila 16 es solo informativa: cuántos duplicados llegaron y se descartaron). Todo queda
guardado en `pruebas/resultados/prueba-fallas-*.log`, que es tu evidencia para el informe.

> Si quieres ver la verificación de nuevo en cualquier momento: `./pruebas/verificar.sh`
> (o `.\pruebas\verificar.ps1`).

### ¿Y si alguna fila dice REVISAR?
Eso **no es malo para la nota**. El docente pide documentar la causa y la corrección. Lo más común:

| Síntoma | Causa probable | Qué hacer |
|---|---|---|
| Outbox pendiente > 0 o SAGA no final > 0 | Aún había mensajes en reintento (hasta 2 min) | Espera 2 min y vuelve a ejecutar `verificar` |
| Facturación procesados = N − k | Hay k mensajes en `q.facturacion.dlq` | Es lo esperado (N − DLQ). Revisa el mensaje en la consola (Get messages) y explica por qué cayó ahí |
| Errores HTTP en la carga | Tu PC no aguanta 50/s | Ejecuta con `TASA=30` y explícalo en el informe |

---

## 6. Alerta de la DLQ

Para demostrar que la alerta funciona:

1. Consola de RabbitMQ → **Exchanges** → `logiandes.comandos` → **Publish message**:
   routing key `facturacion.reservar_credito`, payload `esto no es json`, y en *Properties*
   `message_id=prueba-1` y `type=ReservarCredito`.
2. Facturación lo rechaza (no es JSON válido) y el mensaje va a `q.facturacion.dlq`.
3. Unos 30–40 s después, en http://localhost:9090/alerts aparece **MensajesEnDLQ** en rojo (*firing*). Toma la captura.
4. Después, en la consola → `q.facturacion.dlq` → **Purge** (para que no afecte la verificación).

---

## 7. Entregar

```bash
git add .
git commit -m "Tarea 5: integración asíncrona con RabbitMQ, outbox, idempotencia y SAGA"
git push
git tag entregable-5
git push origin entregable-5
```

Luego completa el informe (`Apellido_Nombre_Tarea5.pdf`, máx. 8 páginas) con tus capturas y la Tabla 1.

---

## 8. Comandos útiles

| Para… | Comando |
|---|---|
| Ver los logs de un servicio | `docker compose logs -f facturacion` |
| Ver solo reintentos y duplicados | `docker compose logs facturacion \| grep -E "Reintento\|Duplicado"` |
| Apagar todo (conserva los datos) | `docker compose down` |
| Apagar y **borrar todo** (empezar de cero) | `docker compose down -v` |
| Regenerar definiciones tras cambiar el .py | `python messaging/generar_definiciones.py` |

## 9. Problemas comunes

| Problema | Solución |
|---|---|
| `rabbitmq-init` se queda "esperando 3 nodos" | `docker compose logs rabbitmq2`. Si dice *inconsistent cluster*, ejecuta `docker compose down -v` y vuelve a levantar |
| `port is already allocated` | Otro programa usa ese puerto. Cambia el número de la izquierda en `ports:` del compose |
| Error `\r` o `bad interpreter` en un `.sh` | El archivo se guardó con fin de línea de Windows. En VS Code cambia CRLF → LF (esquina inferior derecha) |
| Los servicios reinician en bucle | `docker compose logs pedidos`; suele ser que RabbitMQ aún no termina de arrancar. Espera 1 minuto |

---

## 10. ¿Cómo cumple cada punto de la rúbrica?

| Criterio (peso) | Dónde está |
|---|---|
| Clúster y topología (15 %) | `docker-compose.yml` (3 nodos), `rabbitmq.conf` (TLS), `definiciones.json` (quórum, usuarios con permisos mínimos, políticas) |
| Productor, outbox y consumidores idempotentes (25 %) | `services/pedidos/app.py` (pedido + outbox en 1 transacción), `services/comun/mensajeria.py` (confirmaciones, `mensajes_procesados`, ack tras commit, prefetch) |
| DLQ y reintentos (15 %) | DLX + DLQ por dominio, `delivery-limit: 5`, colas de reintento de 5 s / 30 s / 2 min, alerta `MensajesEnDLQ` |
| SAGA y compensaciones (20 %) | `services/orquestador/app.py`, `docs/adr/0006-coordinacion-saga.md` (Parallel Saga, Ford et al.) |
| Validación ante fallas (15 %) | `pruebas/prueba_fallas.*` + `pruebas/verificacion.sql` (Tabla 1) |
| Informe y repositorio (10 %) | `docs/diagramas/` (C4 actualizado, topología, SAGA), borrador del informe |
