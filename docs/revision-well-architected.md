# Revisión Well-Architected de LogiAndes

**Proyecto:** LogiAndes  
**Responsable:** Jorge Andres Espin Reyes  
**Fecha de revisión:** 2026-11-28  
**Proveedor de referencia:** Amazon Web Services  
**Región primaria propuesta:** `us-east-1`  
**Estado:** Revisión inicial de arquitectura  

---

## 1. Objetivo

El propósito de esta revisión es evaluar la arquitectura inicial de LogiAndes mediante el marco AWS Well-Architected e identificar riesgos que puedan afectar:

- La continuidad de la operación.
- La seguridad de los datos.
- La recuperación ante fallas.
- El rendimiento de la plataforma.
- La eficiencia de costos.
- La capacidad operativa del equipo.

La revisión constituye una línea base. Los controles mencionados todavía deben implementarse, probarse y verificarse durante las siguientes tareas del proyecto.

---

## 2. Alcance

La revisión cubre los siguientes componentes:

- Portal web en React.
- Amazon CloudFront.
- AWS WAF.
- Application Load Balancer.
- API basada en un monolito modular.
- Amazon ECS Fargate.
- Workers asíncronos.
- Amazon SQS.
- Amazon EventBridge.
- Amazon RDS for PostgreSQL.
- Amazon DynamoDB.
- Amazon S3.
- Amazon ElastiCache for Redis.
- Amazon CloudWatch.
- AWS CloudTrail.
- AWS Secrets Manager.
- Integraciones con pagos, mapas, correo, SMS y ERP.
- Recuperación Multi-AZ y warm standby selectivo.

La revisión cubre como mínimo estos pilares:

1. Excelencia operativa.
2. Seguridad.
3. Fiabilidad.
4. Eficiencia del rendimiento.
5. Optimización de costos.

---

## 3. Método de evaluación

La arquitectura se evaluó mediante una revisión cualitativa basada en las preguntas y prácticas recomendadas del AWS Well-Architected Framework.

Para cada hallazgo se registró:

- Pilar relacionado.
- Situación encontrada.
- Impacto potencial.
- Nivel de riesgo.
- Acción de mejora.
- Evidencia esperada.
- Tarea del curso donde se abordará.

La revisión deberá repetirse después de implementar la infraestructura y ejecutar las pruebas de carga, restauración y recuperación.

---

## 4. Clasificación de riesgos

### Riesgo alto — HRI

Un hallazgo se clasifica como `HRI`, High Risk Issue, cuando puede provocar:

- Pérdida de pedidos, facturas o documentos críticos.
- Incumplimiento del RTO o RPO.
- Interrupción prolongada del servicio.
- Acceso no autorizado a información sensible.
- Compromiso de credenciales.
- Saturación de un componente crítico.
- Imposibilidad de recuperar la operación.

### Riesgo medio — MRI

Un hallazgo se clasifica como `MRI`, Medium Risk Issue, cuando puede provocar:

- Degradación del servicio.
- Incremento evitable de costos.
- Detección tardía de incidentes.
- Mayor tiempo de diagnóstico.
- Cambios inconsistentes entre ambientes.
- Riesgos parcialmente mitigados.
- Afectación limitada sin pérdida crítica inmediata.

---

## 5. Resumen de resultados

| Pilar | HRI | MRI | Total |
|---|---:|---:|---:|
| Excelencia operativa | 0 | 2 | 2 |
| Seguridad | 1 | 1 | 2 |
| Fiabilidad | 2 | 0 | 2 |
| Eficiencia del rendimiento | 1 | 1 | 2 |
| Optimización de costos | 0 | 2 | 2 |
| **Total** | **4** | **6** | **10** |

La revisión inicial identifica cuatro riesgos altos y seis riesgos medios.

Los riesgos altos requieren tratamiento prioritario antes de considerar que la plataforma está preparada para manejar información productiva crítica.

---

## 6. Registro de riesgos

| ID | Pilar | Hallazgo | Riesgo | Acción de mejora | Tarea |
|---|---|---|---|---|---|
| R-01 | Fiabilidad | La región primaria continúa siendo un punto único de falla. | HRI | Implementar warm standby selectivo, copias interregionales, DNS de failover y un runbook probado. | Tareas 3 y 4 |
| R-02 | Fiabilidad | No existe evidencia de recuperación dentro de los RTO y RPO definidos. | HRI | Automatizar la restauración y ejecutar pruebas trimestrales y simulacros regionales. | Tarea 3 |
| R-03 | Seguridad | La administración y rotación de secretos todavía no está implementada. | HRI | Utilizar AWS Secrets Manager, roles IAM y detección de secretos en CI. | Tarea 2 |
| R-04 | Eficiencia del rendimiento | PostgreSQL puede saturarse por conexiones o consultas de rastreo. | HRI | Separar rastreo en DynamoDB, usar pooling o RDS Proxy y ejecutar pruebas de carga. | Tarea 2 |
| R-05 | Excelencia operativa | Las alarmas, dashboards y runbooks aún no se encuentran codificados. | MRI | Crear dashboards, alarmas de burn rate y procedimientos operativos. | Tarea 2 |
| R-06 | Optimización de costos | No existe un presupuesto ni etiquetado obligatorio por ambiente. | MRI | Configurar AWS Budgets, etiquetas y apagado de ambientes no productivos. | Tarea 2 |
| R-07 | Seguridad | La trazabilidad de las acciones administrativas es incompleta. | MRI | Habilitar AWS CloudTrail, MFA, identidad federada y almacenamiento central de logs. | Tarea 2 |
| R-08 | Eficiencia del rendimiento | La capacidad para soportar 250 solicitudes por segundo no ha sido comprobada. | MRI | Ejecutar pruebas de carga y configurar Auto Scaling. | Tarea 2 |
| R-09 | Excelencia operativa | Los cambios manuales pueden producir deriva entre ambientes. | MRI | Administrar la infraestructura con Terraform y pull requests. | Tarea 2 |
| R-10 | Optimización de costos | La capacidad de warm standby podría sobredimensionarse. | MRI | Replicar únicamente servicios críticos y medir el costo por pedido. | Tarea 4 |

---

# 7. Evaluación por pilar

## 7.1 Excelencia operativa

### Objetivo

Garantizar que LogiAndes pueda ejecutar, monitorear y mejorar su operación mediante procedimientos repetibles, automatizados y medibles.

### Prácticas previstas

- Infraestructura como código mediante Terraform.
- Código fuente y documentación almacenados en Git.
- Cambios revisados mediante pull request.
- Integración y despliegue continuos.
- Logs estructurados.
- Métricas técnicas y de negocio.
- Runbooks para incidentes.
- Postmortems sin culpables.
- Despliegues blue/green o rolling controlado.
- Alarmas basadas en SLO y presupuesto de error.

### Hallazgo R-05: observabilidad y runbooks incompletos

**Clasificación:** MRI

La arquitectura incluye Amazon CloudWatch y AWS CloudTrail, pero todavía no existen dashboards, alarmas y procedimientos operativos implementados como código.

#### Impacto

- Aumento del tiempo medio de detección.
- Diagnóstico lento de incidentes.
- Respuestas inconsistentes.
- Posibilidad de agotar el presupuesto de error sin una advertencia oportuna.

#### Acción de mejora

Crear como mínimo:

- Dashboard de disponibilidad y latencia.
- Dashboard de PostgreSQL.
- Dashboard de colas y workers.
- Dashboard de costos.
- Runbook de indisponibilidad de la API.
- Runbook de saturación de PostgreSQL.
- Runbook de mensajes no procesables.
- Runbook de recuperación regional.

#### Alarmas mínimas

| Señal | Umbral inicial |
|---|---|
| Errores HTTP 5xx | Más de 2 % durante 5 minutos |
| Latencia de escritura p95 | Más de 700 ms durante 10 minutos |
| Latencia de lectura p95 | Más de 400 ms durante 10 minutos |
| Tareas saludables | Menos de 2 en producción |
| CPU de ECS Fargate | Más de 70 % durante 10 minutos |
| Memoria de ECS Fargate | Más de 75 % durante 10 minutos |
| Conexiones de PostgreSQL | Más de 80 % del límite |
| Espacio libre de PostgreSQL | Menos de 20 % |
| Edad del mensaje más antiguo | Más de 2 minutos |
| Cola de mensajes no procesables | Mayor que 0 |

#### Evidencia de cierre

- Dashboards desplegados.
- Alarmas activas.
- Runbooks versionados.
- Simulación de una alarma.
- Registro del tiempo de detección y respuesta.

---

### Hallazgo R-09: riesgo de deriva de configuración

**Clasificación:** MRI

Los cambios manuales en la consola de AWS pueden producir diferencias entre desarrollo, pruebas, producción y recuperación.

#### Impacto

- Ambientes no reproducibles.
- Errores durante despliegues.
- Recuperación regional inconsistente.
- Configuraciones de seguridad diferentes.
- Mayor tiempo para auditar cambios.

#### Acción de mejora

Administrar mediante Terraform:

- Amazon VPC.
- Subredes.
- Grupos de seguridad.
- Application Load Balancer.
- Amazon ECS Fargate.
- Amazon RDS.
- Amazon DynamoDB.
- Amazon S3.
- Amazon SQS.
- Amazon EventBridge.
- Amazon CloudWatch.
- Roles y políticas IAM.
- AWS WAF.

El pipeline deberá ejecutar:
