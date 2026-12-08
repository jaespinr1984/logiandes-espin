# ADR-0003: Desplegar en nube pública AWS, región us-east-1 con dos zonas

**Estado:** Aceptado (actualizado en Tarea 2) · **Fecha:** 2026-11-28

## Contexto

- Se requiere alta disponibilidad (2 zonas) y servicios gestionados para un equipo pequeño [S2].
- Hay créditos educativos de AWS [S3]; no existe región AWS en Ecuador.
- Residencia de datos: la LOPDP de Ecuador permite la transferencia internacional de datos con garantías adecuadas (cláusulas contractuales); **validar con el área legal**.
- Latencia desde Ecuador: `us-east-1` ~80–100 ms, aceptable frente al objetivo p95 < 400 ms.

## Alternativas consideradas

1. **Centro de datos local en Ecuador** (on-premise o colocation).
   - Ventajas: datos en el país; sin dependencia de un proveedor de nube.
   - Desventajas: inversión inicial alta; lograr 2 sitios independientes es caro; el equipo tendría que operar hardware.
2. **Nube híbrida** (BD en Ecuador, cómputo en la nube).
   - Ventajas: datos sensibles en el país.
   - Desventajas: latencia y enlace entre sitios como punto de falla; doble operación.
3. **Nube pública AWS** (`us-east-1`, 2 zonas; DR en `us-east-2`).
   - Ventajas: servicios gestionados (RDS Multi-AZ, S3, ALB), pago por uso, zonas independientes.
   - Desventajas: datos fuera del país; dependencia del proveedor.

## Decisión
Adoptaremos **AWS en `us-east-1`**, distribuyendo los nodos en **dos zonas de disponibilidad** (`us-east-1a`, `us-east-1b`), con `us-east-2` como región de recuperación (ADR-0002). Toda la infraestructura se define con **OpenTofu**, con estado remoto cifrado. La red se segmenta en subred pública (balanceador y bastión), subredes privadas de aplicación (una por zona) y subred de datos sin salida a Internet.

## Consecuencias

- (+) Alta disponibilidad con servicios gestionados y sin inversión inicial.
- (+) Entornos reproducibles con IaC.
- (−) Se requiere un acuerdo de tratamiento de datos con AWS y aviso de transferencia internacional a los clientes.
- (−) Dependencia de AWS; se mitiga usando tecnologías estándar (PostgreSQL, Linux, HTTP) que existen en otros proveedores.

## Cumplimiento

- Política (SCP) que solo permite crear recursos en `us-east-1` y `us-east-2`.
- `tflint` y revisión de `tofu plan` en cada PR.
- Etiquetas obligatorias `proyecto` y `entorno` en todos los recursos.

## Actualización (Tarea 2 · entorno dev)

- El entorno `dev` usa **HAProxy en una instancia EC2 pequeña** en lugar de ALB para reducir costos (recomendación de la Guía 2). Esto deja el **balanceador como punto único de falla en dev**; en producción se mantiene ALB (gestionado y multi-zona).
- Las subredes privadas de aplicación **no tienen salida a Internet** (no se crea NAT Gateway para ahorrar ~USD 32/mes); el servicio de prueba usa Python, que ya viene en la imagen Amazon Linux 2023.

## Actualización (Tarea 4 · residencia de datos)

- La residencia de documentos, evidencias y respaldos se decide en **ADR-0005**: datos en uso en esta región, copia de recuperación cifrada en Ecuador y claves bajo custodia de LogiAndes (Vault). Es coherente con este ADR: no cambia la región de despliegue.
