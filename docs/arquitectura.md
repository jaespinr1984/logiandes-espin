# Documento de arquitectura · Plataforma logística LogiAndes

**Entregable 1 del proyecto integrador · Tarea 1**
Autor: Jorge Espín · Fecha: 2026-11-28 · Versión 1.0
Repositorio: `https://github.com/<usuario>/logiandes-espin` *(reemplazar por el enlace real)*

> Convención: los puntos marcados con **[S#]** son **supuestos** del autor, porque el enunciado no da ese dato. Si el caso de la Sesión 1 dice otra cosa, basta con ajustar el número; la estructura del documento no cambia.

---

## 1. Resumen del caso y alcance

**Problema.** LogiAndes es una empresa de logística que hoy necesita una plataforma en la nube para que sus clientes corporativos creen pedidos y consulten su estado, los operadores de despacho asignen rutas y los conductores reporten ubicación y entregas. La plataforma debe emitir comprobantes electrónicos ante el SRI, cobrar mediante una pasarela de pagos y calcular rutas con un proveedor de mapas.

**Objetivos de la arquitectura.**

1. Registrar pedidos 24/7 sin perder información.
2. Mostrar el rastreo de los envíos casi en tiempo real.
3. Cumplir la facturación electrónica aunque el SRI tenga intermitencias.
4. Proteger los datos de clientes y pagos.
5. Ser simple de operar para un equipo pequeño y con costo controlado.

**Alcance.** Este documento cubre la arquitectura inicial (línea base): características, objetivos de servicio, vistas C4 de contexto y contenedores, revisión Well-Architected y las tres decisiones principales (ADR). No cubre el diseño interno de cada módulo ni la app móvil en detalle.

**Supuestos.**

| Id | Supuesto |
|----|----------|
| S1 | Empresa mediana en Ecuador: ~150 clientes corporativos, ~300 conductores, ~5 000 pedidos/día; picos de hasta **3×** en temporada (noviembre–diciembre). |
| S2 | Equipo de desarrollo de 4 a 6 personas con poca experiencia operando microservicios. |
| S3 | Se usará **AWS** como proveedor (créditos educativos disponibles). No hay región AWS en Ecuador; se usa `us-east-1` (Virginia). |
| S4 | La app del conductor guarda las posiciones en el teléfono cuando no hay señal y las reenvía luego. |
| S5 | Los comprobantes electrónicos deben conservarse **7 años** (normativa tributaria; validar con el área contable). |
| S6 | El SRI no publica un SLA; se asume una disponibilidad efectiva de ~99 % con ventanas de mantenimiento. |
| S7 | Presupuesto de nube de producción objetivo: **≤ USD 1 500/mes**. |

---

## 2. Requisitos y características arquitectónicas

**Requisitos funcionales principales**

| Id | Requisito | Actor |
|----|-----------|-------|
| RF1 | Crear pedidos y consultar su estado | Cliente corporativo |
| RF2 | Asignar pedidos a rutas y conductores | Operador de despacho |
| RF3 | Reportar ubicación y confirmar entregas (foto/firma) | Conductor |
| RF4 | Calcular rutas y geocodificar direcciones | Sistema → proveedor de mapas |
| RF5 | Emitir comprobantes electrónicos | Sistema → SRI |
| RF6 | Cobrar los servicios | Sistema → pasarela de pagos |

**Características arquitectónicas priorizadas (Tabla 1)**

| Prioridad | Característica | Origen (necesidad de negocio) | Explícita / implícita | Métrica | Objetivo |
|---|---|---|---|---|---|
| **1** | **Disponibilidad** | Los clientes registran pedidos 24/7; un pedido no registrado es una venta perdida | Implícita | Solicitudes exitosas (no-5xx) / solicitudes válidas | ≥ 99,9 % mensual (API de pedidos) |
| **2** | **Seguridad** | Datos personales (LOPDP), datos de pago y certificado de firma electrónica del SRI | Explícita | Hallazgos críticos abiertos; % de datos cifrados | 0 hallazgos críticos > 7 días; 100 % cifrado en tránsito y en reposo |
| **3** | **Recuperabilidad** | No se pueden perder pedidos ni comprobantes con validez tributaria | Implícita | RTO / RPO medidos en simulacro | BD transaccional: RTO ≤ 1 h, RPO ≤ 15 min ante desastre regional |
| 4 | Rendimiento | El cliente consulta el estado y el despacho trabaja en tiempo real | Explícita | Latencia p95 de la API; antigüedad de la última posición | p95 < 400 ms; posición visible en < 10 s |
| 5 | Elasticidad | Picos de temporada de hasta 3× [S1] | Implícita | Carga soportada sin romper el SLO de latencia | 3× la carga base (~90 req/s de rastreo + 15 req/s de pedidos) con p95 < 400 ms |
| 6 | Interoperabilidad | Integración obligatoria con SRI, pasarela y mapas | Explícita | % comprobantes autorizados en ≤ 1 h | ≥ 99 % mensual |
| 7 | Operabilidad / observabilidad | Equipo pequeño debe detectar y corregir fallas rápido [S2] | Implícita | Tiempo medio de detección (MTTD) | < 5 min para fallas que consumen presupuesto de error |
| 8 | Costo | Empresa mediana con presupuesto acotado [S7] | Implícita | Costo mensual de nube (AWS Budgets) | ≤ USD 1 500/mes en producción |

**Por qué estas tres son las prioritarias.** La disponibilidad del registro de pedidos es lo que genera ingresos; la seguridad es una obligación legal (LOPDP y firma electrónica) y una brecha tendría un impacto mayor que una caída; la recuperabilidad protege los dos activos que no se pueden reconstruir: pedidos y comprobantes. Las demás se atienden, pero ceden ante estas tres cuando hay conflicto (por ejemplo, se acepta más costo para tener base de datos Multi-AZ).

**Carga estimada (para dimensionar).** 300 conductores × 1 posición cada 10 s = 30 req/s de rastreo; 5 000 pedidos/día ≈ 5 req/s de API en horas pico. En temporada (3×): ~90 y ~15 req/s. Es una carga moderada que no justifica una arquitectura distribuida compleja (ver ADR-0001).

---

## 3. Objetivos de servicio y de recuperación

**Disponibilidad compuesta de las dependencias críticas** (SLA publicados por AWS):

| Ruta crítica | Cálculo | Resultado |
|---|---|---|
| Pedidos / Portal / Rastreo | ALB 99,99 % × EC2 en 2 AZ 99,99 % × RDS Multi-AZ 99,95 % | **≈ 99,93 %** |
| Facturación | Ruta anterior × SRI ~99 % [S6] (si fuera síncrona) | ≈ 98,9 % → por eso es **asíncrona** |

Ningún SLO de la tabla supera el techo de 99,93 %. La facturación no depende de la disponibilidad instantánea del SRI porque los comprobantes se guardan primero en la base de datos (patrón *outbox*) y un proceso los envía con reintentos; su SLO se mide como tiempo máximo hasta la autorización.

**Servicios (Tabla 2a)** — ventana de 30 días = 43 200 min

| Servicio | SLI (fórmula) | SLO y ventana | Presupuesto de error |
|---|---|---|---|
| API de pedidos | Respuestas no-5xx con latencia < 400 ms / solicitudes válidas | 99,9 % · 30 días | ≈ 43 min/mes |
| Rastreo (ingesta) | Posiciones aceptadas (2xx) / posiciones válidas recibidas | 99,5 % · 30 días | ≈ 3,6 h/mes |
| Rastreo (frescura) | Posiciones visibles en el portal < 10 s desde su recepción / posiciones recibidas | 99 % · 30 días | 1 % de posiciones |
| Facturación | Comprobantes autorizados por el SRI en ≤ 1 h desde su emisión / comprobantes emitidos | 99 % · 30 días | 1 % (~1 500 comprobantes/mes) |
| Portal web | Cargas de página 2xx/3xx en < 2 s / cargas totales | 99,5 % · 30 días | ≈ 3,6 h/mes |

*Justificación.* Pedidos tiene el SLO más alto porque es la fuente de ingresos. Rastreo tolera más porque la app reenvía las posiciones [S4]. Facturación tiene una hora de margen porque la normativa permite enviar el comprobante después de emitido; el reto es no acumular rechazos.

**Almacenes de datos (Tabla 2b)**

| Almacén | Tecnología | Falla de una zona (RTO / RPO) | Desastre regional (RTO / RPO) | Justificación |
|---|---|---|---|---|
| BD transaccional (pedidos, clientes, facturación, outbox) | Amazon RDS PostgreSQL Multi-AZ | ≤ 5 min / 0 (réplica síncrona) | **≤ 1 h / ≤ 15 min** | Pérdida de pedidos y comprobantes = pérdida de dinero y riesgo tributario |
| Datos de rastreo (historial de posiciones) | Base `rastreo` en la misma instancia RDS (MVP) | ≤ 5 min / 0 | ≤ 4 h / ≤ 1 h | Dato operativo; la app reenvía su buffer y lo antiguo solo es histórico |
| Documentos (XML/PDF de comprobantes, fotos de entrega) | Amazon S3 versionado + replicación a otra región | No aplica (S3 es multi-zona) | ≤ 1 h / ≤ 15 min | Conservación legal de 7 años [S5] |

*Coherencia.* El RTO regional de 1 h para la BD transaccional se logra restaurando la copia de respaldo replicada en `us-east-2` con IaC ya preparada (ADR-0002); se verifica con un simulacro trimestral.

---

## 4. Vistas de arquitectura (C4)

Los diagramas se mantienen como código en `docs/diagramas/workspace.dsl` (Structurizr DSL). Las imágenes de este documento son su exportación.

### 4.1 Diagrama de contexto (nivel 1)

![Diagrama de contexto](diagramas/c4-contexto.png)

LogiAndes es un único sistema de software con tres tipos de usuario y tres sistemas externos. Todas las comunicaciones usan HTTPS; el conductor usa HTTPS desde la app móvil (MQTT queda como opción futura si el volumen lo exige).

### 4.2 Diagrama de contenedores (nivel 2)

![Diagrama de contenedores](diagramas/c4-contenedores.png)

| Contenedor | Tecnología | Responsabilidad |
|---|---|---|
| App del conductor | App móvil (Flutter) | Envía posiciones y pruebas de entrega; guarda en buffer sin señal |
| Portal web | SPA (React) servida por la aplicación | Interfaz de clientes y operadores |
| Balanceador | AWS Application Load Balancer (HTTPS 443) | Termina TLS, reparte carga, retira nodos con *health checks* |
| Aplicación LogiAndes | Monolito modular Java 21 / Spring Boot en EC2 (Auto Scaling, 2 AZ, mín. 2 nodos) | Módulos: pedidos, despacho, rastreo, facturación, pagos, clientes |
| Worker de integraciones | Mismo artefacto, perfil `worker`, corre en los mismos nodos | Lee el *outbox* y envía comprobantes al SRI con reintentos |
| BD transaccional | RDS PostgreSQL 16 Multi-AZ | Pedidos, clientes, facturación, outbox |
| BD de rastreo | Base `rastreo` (tabla particionada por día) en la misma instancia RDS | Historial de posiciones |
| Almacén de documentos | Amazon S3 (versionado, cifrado, replicación) | Comprobantes y fotos de entrega |
| Secretos | AWS Secrets Manager | Certificado de firma SRI, llaves de la pasarela, credenciales de BD |
| Observabilidad | Amazon CloudWatch | Métricas, logs, alarmas sobre SLO |
| Bastión | EC2 pequeña en subred pública | Único acceso administrativo (SSH solo desde IP del administrador) |

**Componentes redundantes:** balanceador (gestionado, multi-AZ), nodos de aplicación (2 AZ), RDS (Multi-AZ), S3 (multi-zona).

**Puntos únicos de falla que permanecen** (marcados en rojo en el diagrama):

1. **Una sola región activa** (`us-east-1`): mitigado con respaldo y restauración en `us-east-2` (ADR-0002).
2. **Instancia RDS compartida** entre datos transaccionales y de rastreo: Multi-AZ cubre fallas de hardware, pero no la contención de carga; se vigila y se separará si el rastreo afecta la latencia de pedidos (riesgo R-09).
3. **Bastión único:** no está en la ruta del cliente; si cae, solo se pierde la administración hasta recrearlo con IaC.
4. **SRI** (externo): mitigado con el *outbox* y reintentos.

---

## 5. Revisión Well-Architected

**Método.** Se aplicó la lista de verificación de la Guía de laboratorio 1 sobre los cinco pilares exigidos (fiabilidad, seguridad, eficiencia del rendimiento, optimización de costos y excelencia operativa), evaluando la arquitectura propuesta frente a su estado actual (nada implementado todavía).

**Criterio de clasificación.**

- **Alto (HRI):** puede causar caída total, pérdida de datos o una brecha de seguridad, y hoy no tiene mitigación.
- **Medio (MRI):** degrada un SLO, el costo o la operación, o ya tiene una mitigación parcial.

El detalle completo está en `docs/revision-well-architected.md`. Resumen (Tabla 3):

| ID | Pilar | Hallazgo | Riesgo | Acción de mejora | Tarea en que se aborda* |
|---|---|---|---|---|---|
| R-01 | Fiabilidad | Cómputo en un solo nodo (punto único de falla) | **Alto** | 2 nodos en 2 zonas detrás de balanceador con *health checks* | Tarea 2 |
| R-02 | Fiabilidad | Base de datos sin réplica ni respaldo fuera del sitio | **Alto** | RDS Multi-AZ + PITR + copia de respaldos a `us-east-2` | Tarea 3 |
| R-03 | Fiabilidad | Sin plan de recuperación regional probado | **Alto** | Runbook de restauración con IaC y simulacro trimestral | Tarea 3 y Proyecto final |
| R-04 | Fiabilidad | Facturación dependiente en línea del SRI | Medio | Patrón *outbox* + reintentos con *backoff* | Tarea 4 |
| R-05 | Seguridad | Acceso administrativo sin control (SSH abierto) | **Alto** | Bastión único, solo llaves, IP /32, sin root | Tarea 2 |
| R-06 | Seguridad | Secretos (certificado SRI, llaves de pago) en archivos | **Alto** | Secrets Manager + roles IAM de mínimo privilegio; *gitleaks* en el repo | Tarea 2 (repo) y Tarea 4 |
| R-07 | Seguridad | Cifrado en reposo y en tránsito no definido | Medio | TLS en el ALB; cifrado KMS en RDS y S3 | Tarea 3 |
| R-08 | Seguridad | Portal público sin WAF ni límite de tasa | Medio | AWS WAF con reglas gestionadas | Proyecto final |
| R-09 | Rendimiento | Rastreo y transacciones comparten la misma BD | Medio | Tabla particionada + métrica de latencia; separar si p95 > 400 ms | Tarea 3 |
| R-10 | Rendimiento | Sin pruebas de carga para picos 3× | Medio | Prueba de carga (k6) + Auto Scaling por CPU | Tarea 5 |
| R-11 | Costos | Sin presupuesto, alertas ni etiquetas | Medio | AWS Budgets + etiquetas `proyecto` y `entorno` | Tarea 2 |
| R-12 | Costos | Entornos de prueba encendidos 24/7 | Medio | `tofu destroy` al terminar; HAProxy en vez de ALB en dev | Tarea 2 |
| R-13 | Excelencia operativa | Infraestructura creada a mano | **Alto** | OpenTofu con módulos y estado remoto | Tarea 2 |
| R-14 | Excelencia operativa | Sin monitoreo ni alertas ligadas a SLO | **Alto** | Métricas y alarmas de *burn rate* en CloudWatch | Tarea 4 |
| R-15 | Excelencia operativa | Sin CI/CD | Medio | Pipeline con `tofu plan` en cada PR y pruebas de módulos | Tarea 4 |

\* Asignación tentativa según el avance del curso (supuesto): T2 IaC y red, T3 datos y respaldo, T4 observabilidad y CI/CD, T5 escalabilidad. Se ajustará con el sílabo.

**Plan de mejora.** Los 7 riesgos altos tienen acción y tarea asignada; 4 de ellos (R-01, R-05, R-06 parcial, R-13) se cierran en la Tarea 2.

---

## 6. Decisiones arquitectónicas (resumen de ADR)

Texto completo en `docs/adr/`.

| ADR | Decisión | Alternativas descartadas | Compensación aceptada |
|---|---|---|---|
| **0001** Estilo arquitectónico | **Monolito modular** (Spring Boot con módulos de límites estrictos) | Microservicios; arquitectura basada en servicios | Escala como un todo; se exige disciplina de módulos verificada en CI |
| **0002** Estrategia de recuperación | **Multi-AZ** para fallas de zona + **respaldo y restauración** entre regiones (S3 con replicación continua) | Pilot light; warm standby; activo-activo | RTO regional de 1 h en vez de minutos, a cambio de ~10 % del costo de un warm standby |
| **0003** Modelo de despliegue | **Nube pública AWS**, `us-east-1` en 2 zonas, DR en `us-east-2` | Centro de datos local en Ecuador; nube híbrida | Datos fuera del país (requiere garantías LOPDP); dependencia de un proveedor |

**Trazabilidad** (característica → objetivo → decisión → riesgo):

| Característica | SLO / métrica | ADR | Riesgos relacionados |
|---|---|---|---|
| Disponibilidad | API de pedidos 99,9 % | 0001, 0003 | R-01, R-13 |
| Seguridad | 0 críticos > 7 días; 100 % cifrado | 0003 | R-05, R-06, R-07, R-08 |
| Recuperabilidad | RTO ≤ 1 h / RPO ≤ 15 min | 0002 | R-02, R-03 |
| Rendimiento | p95 < 400 ms; posición < 10 s | 0001 | R-09 |
| Elasticidad | 3× sin romper SLO | 0001, 0003 | R-10 |
| Interoperabilidad | 99 % comprobantes ≤ 1 h | 0001 (outbox) | R-04 |
| Operabilidad | MTTD < 5 min | 0001 | R-14, R-15 |
| Costo | ≤ USD 1 500/mes | 0002, 0003 | R-11, R-12 |

---

## 7. Conclusiones y próximos pasos

La propuesta es deliberadamente simple: **un monolito modular en dos zonas, una base de datos PostgreSQL Multi-AZ y S3**, todo en AWS. Cumple los SLO (techo compuesto de 99,93 % frente a un SLO máximo de 99,9 %) con un equipo pequeño y costo acotado.

**Riesgos que permanecen y cómo se abordarán:**

- Región única → simulacro de restauración en `us-east-2` (Tarea 3 y Proyecto final).
- BD compartida entre rastreo y pedidos → medición de latencia y separación si es necesario (Tarea 3).
- Falta de observabilidad y CI/CD → Tarea 4.
- Picos de temporada sin probar → prueba de carga y Auto Scaling (Tarea 5).

**Próximo paso inmediato (Tarea 2):** construir con OpenTofu la red segmentada, dos nodos de aplicación en zonas distintas, el bastión y el balanceador, y demostrar que el servicio sigue respondiendo al perder un nodo.

---

### Referencias (APA 7)

- Amazon Web Services. (2024). *AWS Well-Architected Framework*. https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
- Brown, S. (2023). *The C4 model for visualising software architecture*. https://c4model.com
- Kleppmann, M. (2017). *Designing data-intensive applications*. O'Reilly Media.
- Nygard, M. (2011). *Documenting architecture decisions*. https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions
- Richards, M., & Ford, N. (2020). *Fundamentals of software architecture*. O'Reilly Media.
