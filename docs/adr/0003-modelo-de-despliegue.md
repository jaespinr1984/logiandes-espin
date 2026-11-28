# ADR-0003: Desplegar LogiAndes en nube pública AWS con servicios administrados

**Estado:** Aceptado  
**Fecha:** 2026-11-28  
**Responsable:** Jorge Andres Espin Reyes  
**Proyecto:** LogiAndes

## Contexto

LogiAndes necesita una plataforma disponible, escalable y recuperable para gestionar pedidos, rastreo de envíos, confirmaciones de entrega, facturación e integraciones externas.

La plataforma será administrada inicialmente por un equipo pequeño. Por esta razón, el modelo de despliegue debe reducir la administración de servidores, permitir crecimiento bajo demanda y proporcionar mecanismos administrados de alta disponibilidad, seguridad, respaldo y observabilidad.

Los principales objetivos arquitectónicos son:

- Disponibilidad mensual de al menos 99,90 % para la API de pedidos y el portal.
- RTO máximo de 30 minutos para los servicios transaccionales.
- RPO máximo de 1 minuto para pedidos y facturas.
- Capacidad para soportar picos de 250 solicitudes por segundo.
- Procesamiento de hasta 10 000 eventos de rastreo por minuto.
- Despliegue en al menos dos zonas de disponibilidad.
- Cifrado de datos en tránsito y en reposo.
- Automatización mediante infraestructura como código.
- Control del costo por ambiente y por pedido procesado.
- Posibilidad de implementar recuperación en una segunda región.

No se ha identificado una obligación técnica para mantener infraestructura física propia. Los posibles requisitos de residencia de datos deberán revisarse antes del paso a producción, especialmente por el tratamiento de datos personales, direcciones, comprobantes y evidencias de entrega.

## Características arquitectónicas relacionadas

La decisión se relaciona con las siguientes características:

1. **Disponibilidad:** despliegue redundante en varias zonas.
2. **Recuperabilidad:** capacidad de restauración y contingencia regional.
3. **Seguridad:** identidad, cifrado, secretos y auditoría.
4. **Escalabilidad:** incremento automático de capacidad según la carga.
5. **Rendimiento:** baja latencia entre aplicación y almacenes de datos.
6. **Observabilidad:** métricas, logs, alarmas y trazabilidad centralizada.
7. **Eficiencia de costos:** consumo bajo demanda y eliminación de capacidad innecesaria.
8. **Modificabilidad:** infraestructura versionada y despliegues repetibles.

## Alternativas consideradas

### 1. Nube pública AWS

La aplicación y sus datos se despliegan en Amazon Web Services utilizando servicios administrados.

**Ventajas:**

- Capacidad de aprovisionamiento bajo demanda.
- Servicios administrados con soporte Multi-AZ.
- Escalamiento automático de aplicaciones y almacenamiento.
- Integración con mecanismos de identidad, cifrado y auditoría.
- Menor administración de servidores físicos.
- Posibilidad de automatizar la infraestructura con Terraform.
- Acceso a servicios administrados como ECS Fargate, RDS, DynamoDB, S3, SQS y CloudWatch.
- Capacidad para implementar recuperación en otra región.

**Desventajas:**

- Dependencia tecnológica de AWS.
- Costos variables según consumo.
- Posibles cargos por transferencia de datos.
- Necesidad de gobierno y control financiero.
- Los servicios administrados pueden dificultar una migración futura.
- La selección de regiones debe considerar residencia de datos, latencia y requisitos contractuales.

### 2. Infraestructura local

La aplicación se ejecuta en servidores propiedad de LogiAndes o instalados en un centro de datos contratado.

**Ventajas:**

- Control físico sobre la infraestructura.
- Posibilidad de reutilizar equipos existentes.
- Mayor control directo sobre redes y almacenamiento.
- Costos potencialmente previsibles si la capacidad ya está adquirida.

**Desventajas:**

- Requiere inversión inicial en servidores, almacenamiento y redes.
- Menor elasticidad ante picos de carga.
- LogiAndes asumiría el mantenimiento del hardware.
- La alta disponibilidad exigiría infraestructura duplicada.
- La recuperación ante desastres requeriría un segundo sitio.
- Mayor tiempo para aprovisionar capacidad.
- Mayor responsabilidad sobre parches, respaldos, monitoreo y seguridad física.

Esta alternativa se descarta porque aumenta la carga operativa y no existe una necesidad demostrada de mantener la plataforma localmente.

### 3. Modelo híbrido

Una parte de la plataforma permanece en infraestructura local y otra parte se despliega en AWS.

**Ventajas:**

- Permite integrar sistemas existentes que no pueden migrarse.
- Facilita una transición gradual.
- Puede mantener ciertos datos o aplicaciones en infraestructura local.
- Permite aprovechar servicios cloud sin abandonar sistemas anteriores.

**Desventajas:**

- Requiere conectividad privada o VPN entre ambos ambientes.
- Incrementa la complejidad de seguridad y monitoreo.
- Introduce dependencia de la conexión entre la nube y la infraestructura local.
- Duplica herramientas y procedimientos operativos.
- Puede aumentar la latencia hacia sistemas locales.
- No existe actualmente un sistema local obligatorio que justifique este modelo.

Esta alternativa se descarta para la versión inicial. Podrá revisarse si LogiAndes necesita integrar posteriormente un ERP o sistema local que no pueda exponerse mediante una API segura.

## Decisión

Adoptaremos un modelo de despliegue en **nube pública AWS**, utilizando servicios administrados y una arquitectura regional Multi-AZ.

La región primaria de referencia será:

- **Región primaria:** `us-east-1`.
- **Zonas de disponibilidad:** al menos dos zonas dentro de la región.
- **Región secundaria:** se seleccionará para implementar warm standby después de valorar compatibilidad de servicios, costo, latencia y residencia de datos.

La selección de `us-east-1` es una referencia inicial por su disponibilidad de servicios y ecosistema. Antes de producción se deberá medir la latencia desde Ecuador y verificar los requisitos contractuales y regulatorios relacionados con la ubicación de los datos.

## Arquitectura de despliegue

### Capa de entrada

La entrada a la plataforma utilizará:

- Amazon Route 53 para resolución DNS.
- Amazon CloudFront para distribución de contenido.
- AWS WAF para filtrado de solicitudes maliciosas.
- AWS Shield Standard para protección básica contra ataques DDoS.
- Application Load Balancer para distribuir solicitudes a las tareas de la aplicación.
- Certificados TLS administrados mediante AWS Certificate Manager.

El tráfico externo utilizará HTTPS. No se expondrán directamente las tareas de aplicación ni las bases de datos.

### Capa de presentación

El portal web se construirá como una aplicación React.

Los archivos estáticos se almacenarán en Amazon S3 y se distribuirán mediante Amazon CloudFront.

El bucket de S3:

- No permitirá acceso público directo.
- Utilizará cifrado en reposo.
- Habilitará versionado.
- Será accesible desde CloudFront mediante Origin Access Control.
- Registrará eventos relevantes para auditoría.

### Capa de aplicación

La API y los workers se ejecutarán en Amazon ECS Fargate.

La API implementará un monolito modular con los siguientes módulos:

- Pedidos.
- Rastreo.
- Facturación.
- Identidad.
- Notificaciones.
- Integraciones externas.

La aplicación utilizará:

- Un mínimo de dos tareas activas para la API.
- Distribución de tareas entre dos zonas de disponibilidad.
- Auto Scaling basado en CPU, memoria y cantidad de solicitudes.
- Health checks configurados en el Application Load Balancer.
- Despliegues blue/green o rolling deployment controlado.
- Imágenes almacenadas en Amazon Elastic Container Registry.
- Tareas desplegadas en subredes privadas.
- Roles IAM específicos para cada tarea.

Los workers se escalarán según:

- Profundidad de las colas.
- Edad del mensaje más antiguo.
- CPU y memoria.
- Tiempo promedio de procesamiento.

### Capa de mensajería

Amazon SQS y Amazon EventBridge se utilizarán para desacoplar procesos asíncronos.

Se configurarán:

- Colas independientes para procesos relevantes.
- Reintentos con backoff.
- Colas de mensajes no procesables.
- Tiempo de visibilidad superior al tiempo máximo esperado de procesamiento.
- Alarmas sobre mensajes acumulados.
- Políticas de acceso con mínimo privilegio.
- Identificadores de correlación e idempotencia.

Los procesos asíncronos incluirán:

- Generación de facturas.
- Envío de correos y mensajes.
- Comunicación con el ERP.
- Generación de documentos.
- Procesamiento de confirmaciones de entrega.
- Reintentos de integraciones externas.

### Capa de datos

#### Amazon RDS for PostgreSQL

Amazon RDS for PostgreSQL almacenará:

- Pedidos.
- Facturas.
- Usuarios.
- Confirmaciones de entrega.
- Claves de idempotencia.
- Información transaccional.

La base utilizará:

- Configuración Multi-AZ.
- Cifrado mediante AWS Key Management Service.
- Conexiones TLS.
- Respaldos automáticos.
- Recuperación a un punto en el tiempo.
- Acceso exclusivo desde subredes privadas.
- Grupos de seguridad restrictivos.
- Amazon RDS Proxy o pool de conexiones si las pruebas demuestran saturación.

#### Amazon DynamoDB

Amazon DynamoDB almacenará los eventos de rastreo.

Se habilitarán:

- Recuperación a un punto en el tiempo.
- Cifrado en reposo.
- Capacidad bajo demanda durante la etapa inicial.
- Claves de partición diseñadas para distribuir la carga.
- Políticas de expiración para datos que no deban conservarse indefinidamente.
- Alarmas de throttling y errores.

#### Amazon S3

Amazon S3 almacenará:

- Facturas.
- Comprobantes.
- Evidencias de entrega.
- Exportaciones y respaldos permitidos.

Se configurarán:

- Versionado.
- Cifrado.
- Políticas de ciclo de vida.
- Replicación entre regiones para objetos críticos.
- Bloqueo de acceso público.
- Amazon S3 Object Lock cuando sea necesario conservar documentos sin alteraciones.

#### Amazon ElastiCache for Redis

Amazon ElastiCache se utilizará para:

- Caché de consultas frecuentes.
- Información temporal.
- Reducción de carga sobre PostgreSQL.

Redis no almacenará datos autoritativos. La aplicación deberá continuar funcionando con rendimiento degradado si la caché no está disponible.

### Observabilidad y auditoría

La plataforma utilizará:

- Amazon CloudWatch Metrics para métricas.
- Amazon CloudWatch Logs para logs.
- AWS CloudTrail para auditoría de acciones administrativas.
- AWS X-Ray u OpenTelemetry para trazas distribuidas.
- Amazon EventBridge para eventos operativos.
- Amazon SNS para notificaciones de alarmas.

Se monitorearán como mínimo:

- Disponibilidad de la API.
- Latencia p50, p95 y p99.
- Porcentaje de respuestas 5xx.
- CPU y memoria de las tareas.
- Número de tareas saludables.
- Conexiones de PostgreSQL.
- Espacio disponible y latencia de base de datos.
- Throttling de DynamoDB.
- Profundidad de las colas.
- Edad del mensaje más antiguo.
- Mensajes enviados a la cola de mensajes no procesables.
- Errores de integración.
- Presupuesto de error consumido.

## Diseño de red

La infraestructura utilizará una Amazon VPC distribuida en al menos dos zonas de disponibilidad.

La red se organizará de la siguiente forma:

### Subredes públicas

Contendrán únicamente los componentes que necesiten acceso desde Internet, como:

- Application Load Balancer.
- NAT Gateway, si se utiliza para salida desde subredes privadas.

### Subredes privadas de aplicación

Contendrán:

- Tareas de Amazon ECS Fargate.
- Workers asíncronos.
- Componentes internos de aplicación.

### Subredes privadas de datos

Contendrán:

- Amazon RDS for PostgreSQL.
- Amazon ElastiCache for Redis.

Las bases de datos no tendrán direcciones IP públicas.

Cuando sea posible se utilizarán VPC Endpoints para acceder a:

- Amazon S3.
- Amazon DynamoDB.
- Amazon SQS.
- Amazon ECR.
- AWS Secrets Manager.
- Amazon CloudWatch.

Esto reducirá la exposición a Internet y parte de los costos de transferencia a través de NAT Gateway.

## Seguridad

La arquitectura aplicará los siguientes controles:

- Identidad federada para usuarios administrativos.
- Autenticación multifactor obligatoria.
- Roles IAM con mínimo privilegio.
- Separación de roles de desarrollo, despliegue y administración.
- Cifrado TLS para conexiones.
- Cifrado en reposo con AWS Key Management Service.
- Secretos almacenados en AWS Secrets Manager.
- Rotación de secretos cuando el servicio lo permita.
- AWS CloudTrail habilitado.
- Logs centralizados con retención definida.
- AWS WAF delante de los puntos de acceso públicos.
- Análisis de imágenes de contenedor.
- Bloqueo del despliegue si existen vulnerabilidades críticas no aprobadas.
- Prohibición de credenciales permanentes dentro del código.
- Revisión periódica de grupos de seguridad e identidades.

## Residencia y clasificación de datos

Antes del despliegue productivo, LogiAndes deberá crear un inventario de datos que identifique:

- Tipo de información almacenada.
- Nivel de sensibilidad.
- Región donde se almacena.
- Tiempo de retención.
- Personas y sistemas autorizados.
- Mecanismo de cifrado.
- Procedimiento de eliminación.
- Requisitos contractuales o legales aplicables.

Se deberá revisar el tratamiento de:

- Datos de identificación.
- Direcciones de entrega.
- Datos de contacto.
- Geolocalización.
- Facturas y comprobantes.
- Evidencias de entrega.
- Logs que puedan contener datos personales.

La región definitiva no se aprobará únicamente por precio. También deberá considerar latencia desde Ecuador, disponibilidad de servicios, recuperación ante desastres y requisitos de protección de datos.

## Infraestructura como código

Todos los recursos se definirán mediante Terraform.

El código de infraestructura se almacenará en Git y deberá incluir:

- VPC y subredes.
- Grupos de seguridad.
- Application Load Balancer.
- ECS Fargate.
- Amazon RDS.
- DynamoDB.
- Amazon S3.
- SQS y EventBridge.
- CloudWatch.
- Roles y políticas IAM.
- AWS WAF.
- Secretos y parámetros, sin incluir valores sensibles en el repositorio.

Los cambios deberán pasar por:

1. Pull request.
2. Revisión técnica.
3. Ejecución de `terraform fmt`.
4. Ejecución de `terraform validate`.
5. Análisis de seguridad.
6. Revisión del plan de Terraform.
7. Aprobación antes de aplicar cambios productivos.

No se crearán recursos productivos manualmente, excepto durante una emergencia documentada. Cualquier cambio manual deberá incorporarse posteriormente al código para evitar deriva.

## Estrategia de ambientes

Se utilizarán, como mínimo, los siguientes ambientes:

| Ambiente | Propósito | Disponibilidad |
|---|---|---|
| Desarrollo | Implementación y pruebas de los desarrolladores | Una tarea y recursos reducidos |
| Pruebas | Integración, contratos y validaciones | Configuración cercana a producción |
| Producción | Operación real de LogiAndes | Multi-AZ y mínimo dos tareas |
| Recuperación | Warm standby selectivo | Capacidad mínima en región secundaria |

Los ambientes deberán utilizar cuentas de AWS separadas cuando el nivel de madurez del proyecto lo permita. Como mínimo, producción deberá mantenerse aislada de desarrollo y pruebas.

## Estrategia de despliegue

Los despliegues seguirán estas etapas:

1. Construir la imagen de contenedor.
2. Ejecutar pruebas unitarias.
3. Ejecutar pruebas de integración.
4. Analizar dependencias y vulnerabilidades.
5. Publicar la imagen en Amazon ECR.
6. Desplegar en el ambiente de pruebas.
7. Ejecutar pruebas de humo y contrato.
8. Generar y revisar el plan de infraestructura.
9. Desplegar en producción mediante blue/green o rolling deployment.
10. Verificar health checks, métricas y logs.
11. Revertir automáticamente si se superan los umbrales de error.

El despliegue deberá detenerse o revertirse cuando:

- Los errores 5xx superen el 2 % durante cinco minutos.
- La latencia p95 supere 700 ms durante diez minutos.
- No exista el mínimo de tareas saludables.
- Aparezcan errores críticos de conexión a la base de datos.
- Se detecte una vulnerabilidad crítica sin excepción aprobada.
- Falten secretos o parámetros obligatorios.

## Optimización de costos

Se aplicarán las siguientes medidas:

- Auto Scaling para ECS Fargate.
- DynamoDB en modo bajo demanda durante la etapa inicial.
- Políticas de ciclo de vida en Amazon S3.
- Apagado programado de ambientes no productivos.
- Etiquetas obligatorias por proyecto, ambiente, propietario y centro de costo.
- AWS Budgets para controlar el gasto.
- Alarmas si el costo mensual aumenta más del 20 %.
- Revisión mensual del costo por pedido procesado.
- VPC Endpoints cuando reduzcan costos y exposición.
- Evaluación de Savings Plans después de estabilizar el consumo.
- Retención diferenciada de logs según criticidad.

Las etiquetas mínimas serán:

- `Project = LogiAndes`
- `Environment = Development | Test | Production | DR`
- `Owner = JorgeAndresEspinReyes`
- `ManagedBy = Terraform`
- `CostCenter = AcademicProject`
- `DataClassification = Public | Internal | Confidential`

## Consecuencias

### Consecuencias positivas

- Reduce la administración de servidores.
- Permite escalar según la demanda.
- Facilita el despliegue en varias zonas de disponibilidad.
- Ofrece servicios administrados de base de datos, mensajería y observabilidad.
- Permite automatizar la infraestructura.
- Facilita la recuperación ante desastres.
- Mejora la trazabilidad de cambios.
- Reduce el tiempo necesario para aprovisionar ambientes.
- Proporciona controles integrados de identidad, cifrado y auditoría.

### Consecuencias negativas

- Incrementa la dependencia de AWS.
- Los costos pueden crecer si no se establecen presupuestos.
- Fargate, DynamoDB, SQS y EventBridge dificultan una migración directa.
- El equipo debe aprender servicios y prácticas de AWS.
- La transferencia entre regiones puede generar costos adicionales.
- El diseño Multi-AZ y warm standby aumenta el costo base.
- La residencia de datos debe validarse antes de producción.

## Riesgos aceptados

- Dependencia de la disponibilidad regional de AWS.
- Dependencia tecnológica de servicios administrados.
- Variación mensual de costos.
- Posible latencia desde Ecuador hacia `us-east-1`.
- Costos de salida y replicación de datos.
- Necesidad de revisar requisitos de residencia de datos.
- Posible deriva si se permiten cambios manuales.
- Capacidad inicial basada en estimaciones aún no validadas.

## Medidas de mitigación

- Warm standby selectivo en una segunda región.
- Arquitectura Multi-AZ.
- Infraestructura creada con Terraform.
- Adaptadores para servicios externos.
- Datos exportables en formatos estándar.
- Revisión mensual de costos.
- Pruebas de carga antes de producción.
- Pruebas trimestrales de restauración.
- Simulacros de recuperación.
- Inventario de datos por región.
- Monitoreo de latencia desde las ubicaciones de los usuarios.
- Evaluación periódica de alternativas tecnológicas.

## Cumplimiento

La decisión se verificará mediante las siguientes funciones de aptitud:

1. La API deberá mantener al menos dos tareas saludables en producción.
2. Las tareas deberán estar distribuidas en dos zonas de disponibilidad.
3. La base PostgreSQL deberá utilizar configuración Multi-AZ.
4. Los recursos productivos deberán estar definidos en Terraform.
5. Ninguna base de datos deberá tener acceso público.
6. Todo el tráfico externo deberá utilizar HTTPS.
7. Los datos deberán estar cifrados en reposo.
8. Los secretos no deberán almacenarse en Git ni en imágenes de contenedor.
9. Los administradores deberán utilizar autenticación multifactor.
10. Los cambios de infraestructura deberán pasar por pull request.
11. La aplicación deberá soportar 250 solicitudes por segundo durante 30 minutos.
12. La CPU sostenida deberá permanecer por debajo del 70 % durante la prueba.
13. La latencia p95 deberá ser inferior a 400 ms para consultas y 700 ms para escrituras.
14. Los ambientes deberán tener etiquetas de identificación y costo.
15. La recuperación de PostgreSQL deberá completarse en un máximo de 30 minutos.
16. El inventario de datos deberá identificar la región donde se almacena cada categoría.
17. El costo por pedido deberá calcularse y revisarse mensualmente.
18. AWS CloudTrail deberá registrar las acciones administrativas.

## Criterios de revisión

Este ADR deberá revisarse cuando:

- Cambien los requisitos de residencia de datos.
- La latencia desde Ecuador incumpla los SLO.
- El costo mensual supere el presupuesto aprobado.
- Los servicios administrados seleccionados no cumplan los objetivos.
- LogiAndes necesite integrar infraestructura local.
- Se adopte otro proveedor cloud.
- El tráfico supere significativamente las estimaciones iniciales.
- Se implemente una estrategia multirregional activo-activo.
- Ocurra un incidente relacionado con la región, seguridad o costos.

## Relación con otros ADR

- **ADR-0001:** estilo arquitectónico basado en un monolito modular.
- **ADR-0002:** estrategia de recuperación Multi-AZ y warm standby selectivo.

## Referencias

- Amazon Web Services. (s. f.). *AWS Well-Architected Framework*.
- Amazon Web Services. (s. f.). *AWS Cloud Adoption Framework*.
- Amazon Web Services. (s. f.). *Reliability Pillar: AWS Well-Architected Framework*.
- Amazon Web Services. (s. f.). *Security Pillar: AWS Well-Architected Framework*.
- Amazon Web Services. (s. f.). *Cost Optimization Pillar: AWS Well-Architected Framework*.
- Richards, M., & Ford, N. (2020). *Fundamentals of Software Architecture: An Engineering Approach*. O’Reilly Media.
- Nygard, M. (2011). *Documenting Architecture Decisions*.
