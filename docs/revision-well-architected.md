# Revisión Well-Architected · LogiAndes (línea base)

Fecha: 2026-11-28 · Revisor: Jorge Espín
Método: lista de verificación de la Guía de laboratorio 1 aplicada a los pilares de fiabilidad, seguridad, eficiencia del rendimiento, optimización de costos y excelencia operativa. Se evalúa la arquitectura propuesta (`docs/arquitectura.md`) frente a su estado actual (nada desplegado aún).

## Criterio de clasificación
| Riesgo | Cuándo se asigna |
|---|---|
| **Alto (HRI)** | Puede causar caída total, pérdida de datos o una brecha de seguridad, y hoy no tiene mitigación. |
| **Medio (MRI)** | Degrada un SLO, el costo o la operación, o ya tiene una mitigación parcial. |

## Preguntas revisadas y resultado por pilar

### Fiabilidad
| Pregunta de la lista | Estado | Hallazgo |
|---|---|---|
| ¿Hay redundancia en el cómputo? | No | R-01 |
| ¿Los datos tienen réplica y respaldo fuera del sitio? | No | R-02 |
| ¿Existe un plan de recuperación probado? | No | R-03 |
| ¿Se aíslan las dependencias externas? | Parcial (diseño) | R-04 |

### Seguridad
| Pregunta | Estado | Hallazgo |
|---|---|---|
| ¿El acceso administrativo está restringido y auditado? | No | R-05 |
| ¿Los secretos se gestionan fuera del código? | No | R-06 |
| ¿Datos cifrados en tránsito y reposo? | No definido | R-07 |
| ¿Hay protección en el borde (WAF, límite de tasa)? | No | R-08 |

### Eficiencia del rendimiento
| Pregunta | Estado | Hallazgo |
|---|---|---|
| ¿Los almacenes están separados según su patrón de acceso? | No (BD compartida) | R-09 |
| ¿Se validó la capacidad con pruebas de carga? | No | R-10 |

### Optimización de costos
| Pregunta | Estado | Hallazgo |
|---|---|---|
| ¿Hay presupuesto y alertas? ¿Recursos etiquetados? | No | R-11 |
| ¿Se apagan los recursos que no se usan? | No | R-12 |

### Excelencia operativa
| Pregunta | Estado | Hallazgo |
|---|---|---|
| ¿La infraestructura se gestiona como código? | No | R-13 |
| ¿Hay monitoreo y alertas ligadas a SLO? | No | R-14 |
| ¿Los cambios pasan por un pipeline con revisión? | No | R-15 |

## Registro de riesgos

| ID | Pilar | Hallazgo | Riesgo | Acción de mejora | Tarea en que se aborda* |
|---|---|---|---|---|---|
| R-01 | Fiabilidad | Cómputo en un solo nodo (punto único de falla) | Alto | 2 nodos en 2 zonas detrás de balanceador con health checks | Tarea 2 |
| R-02 | Fiabilidad | Base de datos sin réplica ni respaldo fuera del sitio | Alto | RDS Multi-AZ + PITR + replicación de respaldos a us-east-2 | Tarea 3 |
| R-03 | Fiabilidad | Sin plan de recuperación regional probado | Alto | Runbook con IaC + simulacro trimestral midiendo RTO/RPO | Tarea 3 y Proyecto final |
| R-04 | Fiabilidad | Facturación dependiente en línea del SRI | Medio | Outbox + reintentos con backoff exponencial | Tarea 4 |
| R-05 | Seguridad | Acceso administrativo sin control | Alto | Bastión único, solo llaves SSH, IP /32, sin root | Tarea 2 |
| R-06 | Seguridad | Secretos en archivos de configuración | Alto | Secrets Manager + IAM mínimo privilegio; gitleaks en el repo | Tarea 2 (repo) y Tarea 4 |
| R-07 | Seguridad | Cifrado en reposo/tránsito no definido | Medio | TLS en el ALB; KMS en RDS y S3 | Tarea 3 |
| R-08 | Seguridad | Portal público sin WAF | Medio | AWS WAF con reglas gestionadas y límite de tasa | Proyecto final |
| R-09 | Rendimiento | Rastreo y transacciones en la misma BD | Medio | Tabla particionada; separar si p95 de pedidos > 400 ms | Tarea 3 |
| R-10 | Rendimiento | Sin pruebas de carga para picos 3× | Medio | Prueba k6 + Auto Scaling por CPU | Tarea 5 |
| R-11 | Costos | Sin presupuesto, alertas ni etiquetas | Medio | AWS Budgets + etiquetas proyecto/entorno | Tarea 2 |
| R-12 | Costos | Entornos de prueba encendidos 24/7 | Medio | tofu destroy al terminar; HAProxy en dev | Tarea 2 |
| R-13 | Excelencia operativa | Infraestructura creada a mano | Alto | OpenTofu con módulos y estado remoto | Tarea 2 |
| R-14 | Excelencia operativa | Sin monitoreo ni alertas sobre SLO | Alto | CloudWatch: métricas, logs y alarmas de burn rate | Tarea 4 |
| R-15 | Excelencia operativa | Sin CI/CD | Medio | Pipeline con tofu plan en cada PR | Tarea 4 |

\* Asignación tentativa (supuesto): T2 IaC y red, T3 datos y respaldo, T4 observabilidad y CI/CD, T5 escalabilidad.

## Resumen
- 15 hallazgos: **7 altos** y 8 medios.
- Todos los altos tienen acción y tarea asignada. La Tarea 2 cierra R-01, R-05, R-13 y parte de R-06.

## Actualización tras la Tarea 3 (2026-12-07)

| ID | Estado | Evidencia y ajuste |
|---|---|---|
| R-02 | **Mitigado (dev)** | Clúster Patroni 1 primario + 2 réplicas con quórum síncrono ANY 1 (ADR-0004) y archivado continuo del WAL con pgBackRest cifrado (AES-256) y retención. Failover medido: RTO ≈ 30 s y 0 escrituras perdidas en modo síncrono (`informe-tarea3`). |
| R-03 | **Parcial** | PITR probado tras un borrado accidental (tiempo medido en el informe). Falta el simulacro regional: el repositorio de respaldos se copia fuera del sitio en la Tarea 4 (MinIO distribuido). |
| R-07 | **Parcial** | TLS obligatorio (`hostssl`) y SCRAM-SHA-256 en PostgreSQL; repositorio de respaldos cifrado. Pendiente: cifrado del almacenamiento de objetos con Vault (Tarea 4). |
| R-16 (nuevo) | Medio | Si caen las dos réplicas a la vez, las escrituras se detienen (costo del modo síncrono). Mitigación: alarma de réplicas fuera del quórum (Tarea 4). |
| R-17 (nuevo) | Medio | El RTO (~30 s) lo fija el `ttl` de Patroni; bajarlo a 20 s reduce el RTO pero aumenta el riesgo de conmutaciones falsas por pausas de red. Se mantiene 30 s. |

## Actualización tras la Tarea 7 (2026-12) · Eficiencia del rendimiento

| ID | Estado | Evidencia y ajuste |
|---|---|---|
| R-10 | **Mitigado (dev)** | Escalado automático configurado (HPA por CPU y solicitudes/s; KEDA por cola) y tres perfiles de k6 con umbrales iguales al SLO (`load/`). Medido: de 2 a 6 réplicas en 50 s ante un salto de 6x; disponibilidad ≥ 99,98 % en los cuatro ensayos. Pendiente: p95 < 400 ms por encima de ~13 sol./s. |
| R-18 (nuevo) | Medio | PostgreSQL es el límite compartido: cada réplica abre su propio pool. Mitigado con pool por Pod acotado y `max_connections=300`; siguiente paso: PgBouncer. |
| R-19 (nuevo) | Medio | El borde tiene una sola réplica y el WAF consume CPU por solicitud: llegó a 1,2 CPU en el pico. Siguiente paso: HPA propio para el gateway. |
| R-20 (nuevo) | Medio | Clúster de un nodo: no hubo Pods en *Pending*, pero sí saturación (p95 de 1,2 a 7,1 s en el pico). En la nube: varios nodos y autoescalador de nodos. |
| R-21 (nuevo) | Medio | La API también consume `q.pedidos`, lo que altera la señal de CPU del HPA. Siguiente paso: separar ese consumidor en su propio Deployment. |

| Pregunta del pilar | Antes | Ahora |
|---|---|---|
| ¿La capacidad se ajusta a la demanda? | No: 1 réplica fija | Sí: API 2–6, consumidores 0/1–5 |
| ¿Los recursos se dimensionan con datos? | No: valores iguales para todos | Sí: requests calculados del consumo medido (`04-dimensionar.sh`) |
| ¿Se prueba el rendimiento con carga? | Solo una ráfaga de seguridad | Rampa, pico y sostenida reproducibles |
| ¿Se vigila el rendimiento? | No | Prometheus y tablero de Grafana versionado |
