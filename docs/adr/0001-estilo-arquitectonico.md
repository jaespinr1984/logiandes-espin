# ADR-0001: Adoptar un monolito modular como estilo arquitectónico

**Estado:** Aceptado · **Fecha:** 2026-11-28

## Contexto

- Equipo pequeño (4 a 6 personas) con poca experiencia operando sistemas distribuidos [S2].
- Carga moderada: ~30 req/s de rastreo y ~5 req/s de pedidos; hasta 3× en temporada [S1].
- Características prioritarias: disponibilidad (API de pedidos 99,9 %), seguridad y recuperabilidad; costo ≤ USD 1 500/mes.
- Integraciones externas (SRI, pasarela de pagos, mapas) que pueden fallar y no deben tumbar el registro de pedidos.

## Alternativas consideradas

1. **Microservicios** (un servicio por dominio, cada uno con su BD).
   - Ventajas: escalado y despliegue independientes; aislamiento de fallas por servicio.
   - Desventajas: mucha complejidad operativa (red, observabilidad distribuida, consistencia eventual); cada salto de red reduce la disponibilidad compuesta; costo mayor. Desproporcionado para la carga y el equipo.
2. **Arquitectura basada en servicios** (3 o 4 servicios gruesos con BD compartida).
   - Ventajas: algo de aislamiento con menos piezas que microservicios.
   - Desventajas: sigue exigiendo despliegues coordinados y comunicación por red; la BD compartida limita el beneficio.
3. **Monolito modular** (un artefacto desplegable, módulos con límites estrictos: pedidos, despacho, rastreo, facturación, pagos, clientes).
   - Ventajas: un solo despliegue, transacciones locales, fácil de depurar y operar; se puede extraer un módulo a servicio cuando lo justifique una métrica.
   - Desventajas: escala como un todo; un error grave en un módulo puede afectar a todos.

## Decisión
Adoptaremos un **monolito modular** en Java 21 / Spring Boot (Spring Modulith). Las integraciones externas se ejecutarán de forma **asíncrona** mediante el patrón *outbox* (tabla en PostgreSQL) y un perfil `worker` del mismo artefacto, que corre en todos los nodos y toma trabajos con `SELECT … FOR UPDATE SKIP LOCKED` (sin nodo único).

## Consecuencias

- (+) Menos piezas: menor costo y menor probabilidad de falla; la disponibilidad compuesta queda en ~99,93 %.
- (+) Las caídas del SRI no afectan el registro de pedidos.
- (−) Si el rastreo crece mucho, competirá por CPU con los pedidos; se acepta y se vigila (riesgo R-09). Criterio para extraer el módulo de rastreo: p95 de pedidos > 400 ms durante 2 semanas por causa del rastreo.
- (−) Requiere disciplina para no romper los límites entre módulos.

## Cumplimiento

- **Función de aptitud en CI:** prueba de Spring Modulith / ArchUnit que falla si un módulo accede a clases internas de otro.
- **Prueba de caos:** con el SRI simulado caído, la API de pedidos debe mantener su SLO.
- Revisión trimestral de métricas de latencia por módulo.
