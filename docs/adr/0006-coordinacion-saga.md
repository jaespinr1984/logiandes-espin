# ADR 0006 · Coordinación de la SAGA del flujo de pedido

- **Estado:** Aceptado
- **Fecha:** 2026-12
- **Relacionados:** ADR de la Tarea 1 (características priorizadas), Tarea 3 (PostgreSQL), Tarea 5

## Contexto

El flujo de pedido de LogiAndes toca cuatro servicios con datos propios: pedidos, facturación
(cupo de crédito), rastreo (vehículos) y notificaciones. No podemos usar una transacción
distribuida (2PC). Necesitamos **consistencia eventual**, sin **acoplamiento temporal** (un servicio
caído no debe detener a los demás) y **compensaciones** cuando un paso falla por negocio
(p. ej. «no hay vehículo disponible»).

Pasos (Figura 2 del enunciado):

| Paso | Acción | Servicio | Compensación |
|---|---|---|---|
| T1 | Crear pedido (PENDIENTE) | pedidos | C1 Cancelar pedido |
| T2 | Reservar cupo de crédito | facturación | C2 Liberar cupo (anular factura) |
| T3 | Asignar vehículo | rastreo | C3 Liberar vehículo |
| T4 | Confirmar pedido (CONFIRMADO) | pedidos | — (paso pivote) |

Las características priorizadas en la Tarea 1 que pesan en esta decisión son la
**confiabilidad/disponibilidad**, la **auditabilidad** (saber en qué estado está cada pedido)
y la **evolutividad** (poder agregar pasos, como seguros o aduanas).

## Opciones consideradas

1. **Orquestación**: un orquestador con máquina de estados persistida envía comandos y recibe respuestas.
2. **Coreografía**: cada servicio reacciona a los eventos de los demás; no hay coordinador.

## Decisión

Usamos **orquestación** con un servicio `orquestador` que guarda la máquina de estados en
PostgreSQL (`orquestador.sagas` y `orquestador.saga_historial`), y comunicación **asíncrona**
por RabbitMQ (comandos en `logiandes.comandos`, respuestas como eventos en `logiandes.eventos`).

### Tipo de saga según la taxonomía de Ford et al. (cap. 12)

Las tres dimensiones son comunicación, consistencia y coordinación:

| Dimensión | Nuestra elección |
|---|---|
| Comunicación | **Asíncrona** (RabbitMQ) |
| Consistencia | **Eventual** (cada paso confirma localmente y se compensa si hace falta) |
| Coordinación | **Orquestada** |

Asíncrona + eventual + orquestada corresponde a la **Parallel Saga (aeo)**. La descartada,
asíncrona + eventual + coreografiada, sería la **Anthology Saga (aec)**.

## Compensaciones (trade-offs) según Ford et al.

| Criterio | Orquestación (elegida) | Coreografía (descartada) |
|---|---|---|
| **Acoplamiento** | Medio. Los servicios no se conocen entre sí, pero el orquestador conoce a todos. | Bajo. Cada servicio solo conoce eventos. |
| **Manejo de errores** | **Simple y centralizado.** Las compensaciones están en una sola tabla de transiciones (`TRANSICIONES`). | Complejo. Cada servicio debe saber qué compensar y en qué orden; los errores quedan repartidos. |
| **Estado / auditoría** | **Explícito.** Un `SELECT` muestra en qué paso está cada pedido. | Implícito. Hay que reconstruirlo uniendo eventos de varios servicios. |
| **Escalabilidad** | Buena, porque es asíncrona y el orquestador escala horizontalmente (estado en BD, `FOR UPDATE` por saga). Puede volverse cuello de botella si no se escala. | Muy buena, sin punto central. |
| **Evolutividad** | Agregar un paso cambia solo la tabla de transiciones. | Agregar un paso obliga a tocar varios servicios. |
| **Capacidad de respuesta** | Algo menor, por un salto extra a través del orquestador. | Mayor. |

## Consecuencias

- (+) Las compensaciones C2 → C1 se ven y se prueban en un solo lugar. La verificación del
  Paso 5 comprueba que ninguna saga queda en estado no final.
- (+) El orquestador usa el mismo patrón outbox e idempotencia que los demás servicios, así que
  un reinicio no pierde ni duplica transiciones.
- (−) El orquestador es un componente más que operar. Mitigación: es *stateless* (el estado está en
  PostgreSQL), escala con varias réplicas y en la Tarea 7 se escala con KEDA según la longitud de `q.orquestador`.
- (−) No hay aislamiento entre pasos: otros servicios pueden ver pedidos en estado intermedio
  (PENDIENTE). Mitigación: el estado del pedido es explícito y la UI muestra «en proceso».
- Pendiente: agregar un *timeout* de saga (p. ej. 10 min sin respuesta → compensar).
