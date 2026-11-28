# ADR-0001: Adoptar un monolito modular orientado a dominios

**Estado:** Aceptado  
**Fecha:** 2026-11-28  
**Responsable:** Jorge Andres Espin Reyes  
**Proyecto:** LogiAndes

## Contexto

LogiAndes necesita una plataforma cloud para gestionar pedidos, rastreo de envíos, confirmación de entregas, facturación e integraciones con servicios externos de pagos, mapas, mensajería y contabilidad.

La primera versión de la plataforma debe cumplir los siguientes objetivos:

- Disponibilidad mensual igual o superior al 99,90 % para la API de pedidos.
- RTO máximo de 30 minutos para los servicios transaccionales.
- RPO máximo de 1 minuto para pedidos y facturas.
- Capacidad inicial para soportar picos de 250 solicitudes por segundo.
- Procesamiento de hasta 10 000 eventos de rastreo por minuto.
- Entrega rápida con un equipo de desarrollo pequeño.
- Control de los costos y de la complejidad operativa.
- Posibilidad de evolucionar la arquitectura cuando aumenten la carga y el alcance del negocio.

La plataforma requiere consistencia transaccional para evitar pedidos duplicados, facturas repetidas o pérdida de información. Al mismo tiempo, debe desacoplar los procesos que no necesitan una respuesta inmediata, como notificaciones, integración con el ERP y generación de documentos.

## Características arquitectónicas relacionadas

La decisión considera principalmente las siguientes características:

1. **Disponibilidad:** 99,90 % mensual para pedidos y portal.
2. **Recuperabilidad:** RTO ≤ 30 minutos y RPO ≤ 1 minuto.
3. **Seguridad:** cifrado, mínimo privilegio y trazabilidad.
4. **Rendimiento:** latencia p95 inferior a 400 ms para consultas y 700 ms para escrituras.
5. **Escalabilidad:** soporte de 250 solicitudes por segundo y 10 000 eventos de rastreo por minuto.
6. **Modificabilidad:** cambios estándar implementados en menos de cinco días.
7. **Observabilidad:** métricas, logs y trazas en todos los módulos críticos.
8. **Eficiencia de costos:** evitar infraestructura y operación distribuida innecesarias durante la etapa inicial.

## Alternativas consideradas

### 1. Monolito modular

Consiste en una sola aplicación desplegable, dividida internamente en módulos orientados al dominio:

- Pedidos.
- Rastreo.
- Facturación.
- Identidad y acceso.
- Notificaciones.
- Integraciones externas.

Cada módulo mantiene límites claros, interfaces internas y responsabilidad sobre sus propias reglas de negocio.

**Ventajas:**

- Simplifica las transacciones ACID.
- Reduce la complejidad de despliegue y operación.
- Facilita las pruebas integrales y la depuración.
- Disminuye el costo inicial de infraestructura.
- Reduce la necesidad de administrar múltiples redes, contratos y pipelines.
- Permite una entrega inicial más rápida.

**Desventajas:**

- Los módulos comparten el mismo ciclo de despliegue.
- Un error grave del proceso puede afectar varios módulos.
- El escalamiento se realiza inicialmente sobre toda la aplicación.
- Requiere disciplina para evitar dependencias indebidas entre módulos.

### 2. Arquitectura de microservicios

Cada dominio se implementa y despliega como un servicio independiente.

**Ventajas:**

- Escalamiento independiente por servicio.
- Mayor aislamiento de fallas.
- Despliegues autónomos.
- Posibilidad de utilizar diferentes tecnologías por dominio.

**Desventajas:**

- Incrementa la complejidad de red, seguridad y observabilidad.
- Requiere manejar consistencia distribuida.
- Aumenta la cantidad de pipelines y artefactos desplegables.
- Introduce problemas de comunicación, descubrimiento y versionado de contratos.
- Eleva el costo operativo para un equipo pequeño.
- Dificulta las transacciones entre pedidos, entregas y facturación.

### 3. Monolito tradicional en capas

La aplicación se organiza únicamente en capas técnicas, como presentación, lógica de negocio y persistencia.

**Ventajas:**

- Implementación inicial sencilla.
- Menor cantidad de componentes.
- Curva de aprendizaje reducida.

**Desventajas:**

- Favorece el acoplamiento entre funcionalidades.
- No establece límites claros entre dominios.
- Dificulta la evolución y las pruebas independientes.
- Puede convertirse rápidamente en un monolito difícil de modificar.
- Complica una futura extracción de servicios.

## Decisión

Adoptaremos un **monolito modular orientado a dominios**, desplegado en Amazon ECS
