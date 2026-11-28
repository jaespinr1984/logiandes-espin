# ADR-0002: Implementar recuperación Multi-AZ y warm standby selectivo

**Estado:** Aceptado  
**Fecha:** 2026-11-28  
**Responsable:** Jorge Andres Espin Reyes  
**Proyecto:** LogiAndes

## Contexto

LogiAndes requiere continuidad operativa para registrar pedidos, consultar envíos, confirmar entregas y generar facturas. La pérdida de pedidos o documentos puede afectar los ingresos, la atención al cliente y la trazabilidad de la operación.

La arquitectura inicial se desplegará en Amazon Web Services y utilizará los siguientes almacenes de datos:

- Amazon RDS for PostgreSQL para pedidos, entregas, usuarios y facturas.
- Amazon DynamoDB para eventos de rastreo.
- Amazon S3 para facturas, comprobantes y evidencias de entrega.
- Amazon ElastiCache for Redis para caché y datos temporales no autoritativos.

La alta disponibilidad dentro de una región protege ante fallas de instancias y zonas de disponibilidad, pero no cubre completamente una interrupción regional, corrupción lógica, eliminación accidental o despliegue defectuoso.

Por lo tanto, la estrategia debe combinar alta disponibilidad, respaldos, recuperación a un punto en el tiempo y capacidad mínima en una segunda región.

## Objetivos de recuperación

| Servicio o almacén | Impacto de una interrupción | RTO | RPO |
|---|---|---:|---:|
| Amazon RDS PostgreSQL | Impide crear pedidos, confirmar entregas y generar facturas | ≤ 30 minutos | ≤ 1 minuto |
| Amazon DynamoDB | Impide registrar o consultar eventos recientes de rastreo | ≤ 60 minutos | ≤ 5 minutos |
| Amazon S3 | Impide consultar facturas, comprobantes y evidencias | ≤ 4 horas | ≤ 15 minutos |
| Portal web | Impide el acceso de clientes y operadores | ≤ 30 minutos | No aplica |
| API de pedidos | Impide registrar y consultar pedidos | ≤ 30 minutos | Depende de PostgreSQL |
| Workers asíncronos | Retrasa facturación, notificaciones e integración con el ERP | ≤ 60 minutos | Depende de las colas |
| Amazon ElastiCache | Puede degradar el rendimiento, pero no debe provocar pérdida de datos autoritativos | ≤ 60 minutos | No aplica |

Los objetivos se priorizan según el impacto en el negocio. Pedidos y facturación requieren los valores más exigentes porque representan transacciones comerciales y datos que no deben duplicarse ni perderse.

## Características arquitectónicas relacionadas

Esta decisión responde principalmente a las siguientes características:

1. **Disponibilidad:** 99,90 % mensual para pedidos y portal.
2. **Recuperabilidad:** RTO ≤ 30 minutos y RPO ≤ 1 minuto para información transaccional.
3. **Seguridad:** cifrado y control del acceso a respaldos.
4. **Observabilidad:** detección de fallas en menos de cinco minutos.
5. **Eficiencia de costos:** evitar una arquitectura activo-activo innecesaria en la etapa inicial.
6. **Fiabilidad:** tolerar fallas de tareas, instancias, zonas y, de forma controlada, de la región primaria.

## Alternativas consideradas

### 1. Backup y restauración

La infraestructura de la región secundaria se crea después de declarar el desastre. Los datos se recuperan desde respaldos y la aplicación se despliega nuevamente.

**Ventajas:**

- Menor costo operativo.
- No requiere capacidad permanente en una segunda región.
- Es apropiada para sistemas con RTO de varias horas.
- Simplifica la consistencia entre regiones.

**Desventajas:**

- El aprovisionamiento puede tardar más de 30 minutos.
- La recuperación depende de la disponibilidad y validez de los respaldos.
- Puede incumplir el RTO de pedidos y facturación.
- Aumenta el riesgo de errores durante una emergencia.
- Requiere descargar, restaurar, configurar y validar todos los componentes.

Esta alternativa no se selecciona como estrategia principal porque podría superar el RTO de 30 minutos.

### 2. Pilot light

Mantiene en una segunda región solo los servicios esenciales de datos y configuración. El cómputo se despliega o escala cuando ocurre una contingencia.

**Ventajas:**

- Costo menor que warm standby.
- Reduce el tiempo de recuperación frente a backup y restauración.
- Mantiene una copia de los datos críticos.

**Desventajas:**

- Requiere desplegar y validar el cómputo durante el incidente.
- Puede superar el RTO si el aprovisionamiento falla.
- Existe riesgo de diferencias entre la configuración primaria y secundaria.
- Requiere automatización completa mediante infraestructura como código.

Esta alternativa es viable, pero introduce más trabajo durante la emergencia.

### 3. Warm standby selectivo

Mantiene una capacidad mínima funcional en una segunda región. Durante una contingencia, la capacidad se amplía y el tráfico se redirige mediante DNS.

**Ventajas:**

- Permite cumplir un RTO de 30 minutos.
- Mantiene componentes esenciales previamente desplegados.
- Reduce las actividades manuales durante una emergencia.
- Permite ejecutar pruebas periódicas de recuperación.
- Tiene menor costo y complejidad que activo-activo.

**Desventajas:**

- Mantiene capacidad que normalmente no atiende tráfico productivo.
- Requiere replicación y supervisión entre regiones.
- Puede aparecer deriva entre los ambientes.
- La conmutación no es instantánea.
- Se deben probar regularmente los procedimientos de escalamiento y DNS.

### 4. Activo-activo multirregional

Las dos regiones atienden tráfico productivo al mismo tiempo.

**Ventajas:**

- RTO muy bajo.
- Mayor tolerancia a una interrupción regional.
- Distribución geográfica del tráfico.

**Desventajas:**

- Mayor costo de cómputo, datos y operación.
- Requiere resolver conflictos de escritura.
- Incrementa la complejidad de identidad, observabilidad y despliegue.
- PostgreSQL necesitaría una estrategia adicional para escrituras multirregionales.
- Podría generar pedidos o facturas duplicadas si la idempotencia falla.

Esta alternativa se descarta para la versión inicial porque su costo y complejidad no están justificados.

## Decisión

Adoptaremos una estrategia de **alta disponibilidad Multi-AZ en la región primaria y warm standby selectivo en una segunda región**.

La región primaria será `us-east-1`. La región secundaria se seleccionará después de verificar disponibilidad de servicios, costo, latencia y requisitos contractuales de residencia de datos.

La recuperación se implementará por componente de la siguiente manera.

### Amazon RDS for PostgreSQL

- Configuración Multi-AZ en la región primaria.
- Respaldos automáticos habilitados.
- Recuperación a un punto en el tiempo.
- Retención inicial de respaldos de 35 días.
- Copia automatizada de snapshots hacia la región secundaria.
- Cifrado con AWS Key Management Service.
- Prueba trimestral de restauración en una red aislada.
- Uso de claves de idempotencia para evitar pedidos o facturas duplicadas después de una recuperación.

La copia interregional basada solamente en snapshots puede no garantizar por sí sola un RPO de un minuto. Antes de producción se deberá validar una réplica de lectura entre regiones o una alternativa administrada compatible con el RPO definido.

### Amazon DynamoDB

- Recuperación a un punto en el tiempo habilitada.
- Exportación diaria hacia Amazon S3.
- Diseño idempotente para reprocesar eventos.
- Evaluación de DynamoDB Global Tables si las pruebas demuestran que el RPO de cinco minutos no puede alcanzarse con exportaciones y reproceso.

### Amazon S3

- Versionado habilitado.
- Replicación entre regiones para facturas y evidencias críticas.
- Cifrado en reposo con AWS Key Management Service.
- Políticas de ciclo de vida para controlar costos.
- Amazon S3 Object Lock cuando la política documental requiera impedir modificaciones o eliminaciones.
- Validación periódica del estado de replicación.

### Amazon ECS Fargate

- Definiciones de tareas almacenadas como código.
- Imágenes de contenedor disponibles en ambas regiones.
- Capacidad mínima del portal, API y workers en la región secundaria.
- Auto Scaling para aumentar tareas después de la conmutación.
- Variables de ambiente y configuración administradas mediante AWS Systems Manager Parameter Store o AWS Secrets Manager.

### Amazon SQS y Amazon EventBridge

- Colas configuradas con reintentos y colas de mensajes no procesables.
- Infraestructura equivalente creada en ambas regiones.
- Mensajes diseñados para ser idempotentes.
- Procedimiento documentado para detener productores en la región primaria antes de activar productores en la región secundaria.
- Monitoreo de la edad del mensaje más antiguo y profundidad de las colas.

### Portal web

- Código estático replicado en Amazon S3.
- Distribución mediante Amazon CloudFront.
- Configuración preparada para utilizar el origen secundario.
- Pruebas posteriores al failover para verificar autenticación, consulta de pedidos y carga de documentos.

### Amazon ElastiCache for Redis

Redis no almacenará información autoritativa. La pérdida de la caché será aceptable.

Durante una recuperación:

- Se creará o activará un clúster en la región secundaria.
- La aplicación continuará operando con rendimiento reducido si Redis no está disponible.
- La caché se reconstruirá desde las fuentes de datos autoritativas.
- No se restaurarán datos temporales si no son necesarios para la operación.

### DNS y conmutación

Se utilizará Amazon Route 53 con comprobaciones de estado y registros preparados para failover.

La conmutación no será completamente automática en la versión inicial. La activación requerirá autorización técnica para evitar un failover innecesario o una condición de split-brain.

## Secuencia de recuperación

La recuperación regional seguirá este orden:

1. Detectar y confirmar la interrupción regional.
2. Declarar formalmente el incidente.
3. Detener despliegues y cambios no esenciales.
4. Verificar el último punto de recuperación disponible.
5. Restaurar o promover la base transaccional en la región secundaria.
6. Verificar DynamoDB, S3 y la configuración de seguridad.
7. Actualizar secretos y endpoints de datos.
8. Escalar la API y los workers en la región secundaria.
9. Ejecutar pruebas de humo.
10. Redirigir el tráfico mediante Amazon Route 53.
11. Verificar pedidos, rastreo, facturación y documentos.
12. Comunicar el estado del servicio.
13. Monitorear errores, latencia, colas y consistencia.
14. Registrar los tiempos reales de RTO y RPO.

## Criterios para activar el plan

El plan podrá activarse cuando ocurra una de estas condiciones:

- Interrupción regional confirmada.
- Pérdida prolongada de conectividad con la región primaria.
- Imposibilidad de recuperar la API y la base de datos dentro del RTO.
- Corrupción grave de datos que requiera recuperación a un punto anterior.
- Incidente de seguridad que exija aislar la región primaria.
- Fallo generalizado que afecte varias zonas de disponibilidad.

Una falla de una sola tarea, instancia o zona no deberá activar la recuperación regional porque será atendida por la configuración Multi-AZ.

## Consecuencias

### Consecuencias positivas

- Protege la operación ante fallas de instancias y zonas.
- Reduce la dependencia de una sola región.
- Permite comprobar la recuperación antes de una emergencia real.
- Mantiene un costo menor que una arquitectura activo-activo.
- Facilita el cumplimiento de los RTO y RPO definidos.
- Protege pedidos, facturas, rastreo y documentos mediante mecanismos diferentes según su importancia.

### Consecuencias negativas

- Incrementa el costo mensual por capacidad secundaria.
- Requiere replicación, respaldos y almacenamiento adicional.
- Aumenta la complejidad de monitoreo y seguridad.
- Exige mantenimiento continuo del runbook.
- Introduce riesgo de deriva entre regiones.
- La conmutación requiere intervención controlada.
- El retorno a la región primaria requiere un procedimiento específico.

## Riesgos aceptados

- La pérdida regional puede provocar una interrupción cercana al RTO.
- Algunos mensajes asíncronos podrían requerir reprocesamiento.
- Redis perderá información temporal.
- La réplica secundaria podría presentar retraso.
- La restauración desde snapshots puede no cumplir el RPO de un minuto si no se complementa con replicación continua.
- Una conmutación incorrecta puede producir escrituras en ambas regiones.

## Medidas de mitigación

- Infraestructura definida con Terraform.
- Configuraciones versionadas en Git.
- Prohibición de cambios manuales no documentados.
- Cifrado de datos y respaldos.
- Monitoreo del retraso de replicación.
- Alarmas de errores, latencia y disponibilidad.
- Pruebas trimestrales de restauración.
- Simulacro semestral de failover regional.
- Validación de idempotencia.
- Revisión mensual del costo del ambiente secundario.
- Registro de decisiones y resultados de cada prueba.

## Cumplimiento

La decisión se verificará mediante las siguientes funciones de aptitud:

1. Restaurar PostgreSQL en un ambiente aislado en un máximo de 30 minutos.
2. Verificar que la pérdida de datos transaccionales no supere un minuto.
3. Recuperar la consulta de rastreo en un máximo de 60 minutos.
4. Verificar que la brecha de eventos de rastreo no supere cinco minutos.
5. Recuperar documentos críticos en un máximo de cuatro horas.
6. Verificar la replicación de objetos críticos de Amazon S3.
7. Ejecutar pruebas de humo antes de actualizar DNS.
8. Confirmar que una solicitud repetida no genere otro pedido o factura.
9. Validar que la región secundaria pueda escalar la API hasta la capacidad mínima definida.
10. Registrar el tiempo real de detección, decisión, recuperación y validación.
11. Documentar cualquier incumplimiento del RTO o RPO.
12. Actualizar el runbook después de cada prueba o incidente.

## Plan de pruebas

### Prueba trimestral de restauración

- Restaurar PostgreSQL en una red aislada.
- Validar integridad referencial.
- Ejecutar consultas de pedidos y facturas.
- Comparar el punto recuperado con el RPO establecido.
- Eliminar los recursos temporales al finalizar.

### Simulacro semestral de failover

- Detener temporalmente el acceso al ambiente primario de prueba.
- Activar la región secundaria.
- Escalar la API y los workers.
- Ejecutar pruebas de pedidos, rastreo, facturación y documentos.
- Medir el tiempo total de recuperación.
- Revisar diferencias entre Terraform y los recursos desplegados.
- Crear un informe con hallazgos y acciones correctivas.

## Criterios de revisión

Este ADR deberá revisarse cuando ocurra alguna de las siguientes situaciones:

- El RTO real supere 30 minutos.
- El RPO real supere un minuto para PostgreSQL.
- El costo de indisponibilidad justifique una arquitectura activo-activo.
- Aumente significativamente el volumen de pedidos.
- Cambien los requisitos legales o contractuales de residencia de datos.
- Se adopte Amazon Aurora Global Database o DynamoDB Global Tables.
- Se produzca un incidente regional real.
- Se modifique el proveedor cloud o el modelo de despliegue.

## Relación con otros ADR

- **ADR-0001:** estilo arquitectónico basado en un monolito modular.
- **ADR-0003:** modelo de despliegue en nube pública AWS.

## Referencias

- Amazon Web Services. (s. f.). *AWS Well-Architected Framework*.
- Amazon Web Services. (s. f.). *Disaster Recovery of Workloads on AWS*.
- Amazon Web Services. (s. f.). *Reliability Pillar: AWS Well-Architected Framework*.
- Kleppmann, M. (2017). *Designing Data-Intensive Applications*. O’Reilly Media.
- Nygard, M. (2011). *Documenting Architecture Decisions*.
