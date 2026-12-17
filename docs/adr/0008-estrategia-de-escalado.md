# ADR 0008 · Estrategia de escalado automático: HPA para la API y KEDA para los consumidores

- **Estado:** Aceptado · **Fecha:** 2026-12-16
- **Relacionados:** ADR 0006 (SAGA), ADR 0007 (malla), Tarea 7
- **Numeración:** el enunciado de la Tarea 7 fija este nombre de archivo. El número 0008 ya lo usaba
  `0008-validacion-jwt.md` (Tarea 6); se conservan ambos para no romper las referencias existentes.

## Contexto
La demanda de LogiAndes llega a 3 veces la media en temporada (Tarea 1). La API recibe carga HTTP; los
consumidores reciben carga por colas y pasan horas sin trabajo. El SLO de la API es p95 < 400 ms y 99,9 % de
solicitudes correctas. El clúster es un solo nodo de laboratorio y PostgreSQL limita las conexiones totales.

## Opciones
| Opción | A favor | En contra |
|---|---|---|
| Réplicas fijas para el pico | Sin tiempo de reacción | Recursos ociosos casi siempre |
| HPA solo por CPU | Sencillo | No ve las colas: un consumidor lento por espera de BD no consume CPU; no baja a cero |
| **HPA (CPU + solicitudes/s) y KEDA (cola)** | Cada servicio escala con la señal que representa su demanda; escala a cero | Más componentes (Prometheus Adapter, KEDA) |

## Decisión
Se adopta la configuración **ajustada** (`scaling/ajustada`).

| Servicio | Señal | Mín.–máx. | Motivo |
|---|---|---|---|
| pedidos | CPU del contenedor 60 % y 6 sol./s por Pod (gana la mayor) | 2–6 | N+1; 6 es ~65 % de las 9-10 sol./s por Pod con las que aún se cumplía p95 < 400 ms. Las ~24 de la Tarea 6 no sirven de referencia: allí no se medía con toda la SAGA bajo carga |
| facturacion | `q.facturacion`, 20 mensajes/réplica | 0–5 | SLO de 1 h: tolera el arranque en frío |
| notificaciones | `q.notificaciones`, 20 | 0–4 | Un aviso tardío no afecta al pedido |
| rastreo | `q.rastreo`, 20 | **1**–5 | SLO de frescura < 10 s: un arranque en frío lo consumiría |
| orquestador | `q.orquestador`, 20 | 1–3 | Interviene en todos los pasos; fijo sería el cuello de botella |

- KEDA lee la cola por la API HTTP de RabbitMQ porque cuenta también los mensajes **sin confirmar**: con AMQP
  solo vería los listos y podría apagar un consumidor que aún procesa.
- Los Deployments autoescalados no declaran `replicas`.
- Cierre ordenado (SIGTERM → no listo → deja de consumir → vacía el outbox → sale) para que reducir réplicas no pierda trabajo.

### Parámetros que se comparan
| Parámetro | Inicial (`scaling/inicial`) | Ajustada (`scaling/ajustada`) | Qué se espera |
|---|---|---|---|
| HPA, ventana de bajada | 30 s | 180 s | Evitar que baje y vuelva a subir |
| HPA, política de bajada | 100 % / 15 s | 1 Pod / 30 s | Bajada gradual |
| KEDA `pollingInterval` | 15 s | 5 s | Activación más rápida desde cero |
| KEDA `cooldownPeriod` | 30 s | 180 s | Superar los 120 s del último reintento: el mensaje no encuentra el consumidor apagado |
| KEDA, ventana de bajada | 30 s | 120 s | Menos cambios de réplicas |

## Resultados medidos
Carga base de 8 sol./s; detalle en `load/resultados/`.

| Perfil | Réplicas API | Reacción (1.ª / completa) | p95 | Errores | Oscilaciones API / factur. / notif. |
|---|---|---|---|---|---|
| Rampa, inicial | 2–5 | se anticipó (CPU) | 1.666 ms | 0 % | 0 / 11 / 5 |
| Pico, inicial | 2–6 | 30 s / 50 s | 7.115 ms | 0,014 % | 1 / 9 / 6 |
| Sostenida, inicial | 2–5 | 60 s / 60 s | 501 ms | 0 % | 3 / 5 / 7 |
| **Pico, ajustada** | 2–6 | 30 s / 50 s | **1.250 ms** | 0 % | **1 / 1 / 1** |

- El ajuste redujo las oscilaciones y el p95 del pico. No cambió el tiempo de reacción (la subida es igual) ni el arranque
  en frío: un pedido con los consumidores en cero se confirmó en 18 s (inicial) y 21 s (ajustada), así que consultar
  cada 5 s no mostró ventaja en ese caso. Hay una sola repetición por configuración.
- El SLO de disponibilidad se cumple en los cuatro ensayos. El de latencia no se cumple en ningún perfil completo; sí con
  cargas de hasta unas 13 sol./s. No hubo Pods en *Pending*: el límite es la saturación del nodo.
- Con base 15 la plataforma no aguantó (rampa 13,3 % y pico 36,7 % de errores; `load/resultados/antes-ajuste-carga`).
- Sin dato: Prometheus no recibió las colas de facturación y notificaciones en estos ensayos; KEDA sí las leía.

## Consecuencias
- (+) La capacidad sigue a la demanda y los consumidores sin trabajo no consumen recursos.
- (−) Más réplicas del servicio implican más conexiones a PostgreSQL: se acotó el pool por Pod y se subió
  `max_connections` a 300. Con más nodos haría falta PgBouncer.
- (−) Ventanas de bajada largas mantienen Pods unos minutos más después de cada pico.
- (−) La API también consume `q.pedidos`, y ese trabajo entra en la señal de CPU del HPA: puede pedir réplicas sin que haya
  más solicitudes. Siguiente paso: separar ese consumidor en su propio Deployment.
- (−) Más réplicas de la API no compensan la saturación de los componentes compartidos (borde, PostgreSQL, RabbitMQ).
- (−) Si Prometheus o RabbitMQ no responden, el escalado se queda sin esa señal; el HPA conserva la CPU.
