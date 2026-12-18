# Guía de actuación ante alertas (runbook)

SLO: 99,9 % de las solicitudes válidas a la API sin error 5xx en 30 días (presupuesto: 0,1 %, unos 43 min de caída total al mes) y p95 < 400 ms. Se mide en el borde.

**Canales:** `page` → guardia, se atiende de inmediato; `ticket` → horario de trabajo. Se ven en `kubectl -n monitoreo logs deploy/guardia`.

**Siempre primero:** abrir el tablero *LogiAndes · SLO y operación* y anotar la hora de inicio. ¿Error, latencia o cola? ¿Un servicio o todos? En *Avisos y errores*, abrir un registro y pulsar **Traza**: el tramo en rojo señala el componente.

## PresupuestoConsumoRapido
Consumo ≥ 14,4× en 1 h y en 5 min: a ese ritmo, el presupuesto del mes se agota en unos 2 días. **Actuar ya.**
1. `kubectl -n logiandes get pods -o wide` y `kubectl get nodes`: ¿Pods caídos o un nodo perdido?
2. Panel *Nodos PostgreSQL que aceptan escrituras*: si es 0, ver **BaseSinPrimario**.
3. ¿Hubo un despliegue en la última hora? `kubectl -n logiandes rollout undo deployment/pedidos`.
4. Si hay 502/504 y los Pods están sanos, revisar el borde: `kubectl -n logiandes logs deploy/gateway -c gateway --tail=50`.
5. Se cierra cuando la ventana de 5 min vuelve a menos de 14,4×. Si se gastó más del 20 % del presupuesto, hacer revisión posterior sin culpables.

## PresupuestoConsumoMedio
Consumo ≥ 6× en 6 h: mismas comprobaciones, en el mismo turno. Suele ser una degradación parcial (una réplica, una ruta).

## PresupuestoConsumoLento
Errores pequeños y constantes. Crear tarea. Si el presupuesto restante baja del 25 %, detener cambios que no sean de fiabilidad.

## LatenciaAltaApi
1. *Transacciones en la base: p95*. Si subió, el problema está en los datos: ¿réplica síncrona lenta?, ¿conexiones al límite?
2. Si la base está bien, comprobar réplicas y CPU: `kubectl -n logiandes get hpa`. ¿Está en el máximo?
3. En el máximo y con demanda real: subir `maxReplicas` solo si caben las conexiones (réplicas × 12 < 300).

## AvisosTardios
Los avisos esperan en `q.notificaciones`. Ver **ColaAtascada**. El pedido no está en riesgo: solo se retrasa el aviso.

## BaseSinPrimario
Patroni promueve una réplica solo; lo normal es recuperarse en unos 30 s.
1. `docker exec pg-1 patronictl -c /etc/patroni/patroni.yml list` (o en `pg-2`, `pg-3`).
2. Si en 2 min no hay *Leader*: comprobar etcd, que necesita 2 de 3: `docker ps --filter name=etcd`.
3. **No** promover a mano mientras el antiguo primario pueda seguir escribiendo.
4. Nodo caído: `docker start pg-N`; se reincorpora como réplica.

## BaseConDosPrimarios
Riesgo de datos divergentes. **Detener la entrada**: `kubectl -n logiandes scale deployment/gateway --replicas=0`. Identificar al líder legítimo (el que tiene la clave en etcd, según `patronictl list`), parar el otro y comparar antes de reabrir.

## MensajesEnDLQ
Mensajes que agotaron tres reintentos (5 s, 30 s, 2 min) o son inválidos. No se pierden, pero su pedido quedó a medias.
1. Leer la causa en la cabecera `x-ultimo-error` (consola de RabbitMQ) o en los registros del servicio.
2. Corregir la causa y **después** devolverlos a la cola. La idempotencia por `message_id` evita efectos dobles.

## ColaAtascada
1. ¿Hay consumidores? `kubectl -n logiandes get deploy,scaledobject`. Con 0 réplicas y mensajes, revisar KEDA.
2. Consumidores activos pero lentos: ver la base y la tasa de reintentos.

## NodoNoDisponible
Los Pods se reubican tras 30 s y el balanceador externo retira el nodo en unos 4 s. Comprobar que no queden Pods *Pending*. Para mantenimiento: `kubectl drain <nodo> --ignore-daemonsets --delete-emptydir-data`, y `kubectl uncordon <nodo>` al terminar.

## AtaqueEnElBorde
El WAF ya está bloqueando. Revisar IP y reglas (`k8s/pruebas/waf-hallazgos.sh`). Si es un cliente legítimo, añadir una exclusión **acotada** a ruta y campo (ADR 0009); nunca desactivar el WAF.
