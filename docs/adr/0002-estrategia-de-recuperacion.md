# ADR-0002: Usar Multi-AZ para fallas de zona y respaldo-restauración entre regiones para desastres

**Estado:** Aceptado · **Fecha:** 2026-11-28

## Contexto

- Objetivos (sección 3): BD transaccional RTO ≤ 1 h / RPO ≤ 15 min ante desastre regional; ante falla de una zona, RTO ≤ 5 min / RPO 0.
- Documentos con conservación legal de 7 años [S5].
- Presupuesto acotado [S7]; la caída de una región completa de AWS es poco frecuente, la de una zona o un nodo es más probable.

## Alternativas consideradas

1. **Respaldo y restauración** (backup & restore) en otra región.
   - Ventajas: costo muy bajo (solo almacenamiento de copias). Simple.
   - Desventajas: RTO de horas si no está automatizado.
2. **Pilot light** (BD réplica encendida en otra región, cómputo apagado).
   - Ventajas: RPO de segundos, RTO ~30 min.
   - Desventajas: paga una réplica de BD permanente (~+40 % del costo de BD).
3. **Warm standby** (entorno reducido siempre encendido en otra región).
   - Ventajas: RTO de minutos.
   - Desventajas: casi duplica el costo; más operación.
4. **Activo-activo multirregión.**
   - Ventajas: RTO/RPO casi cero.
   - Desventajas: complejidad de datos (escrituras en dos regiones) y costo muy altos; fuera de alcance.

## Decisión
Adoptaremos una estrategia **por niveles**:

- **Falla de nodo o de zona:** 2+ nodos en 2 zonas tras el balanceador y **RDS PostgreSQL Multi-AZ** (failover automático).
- **Desastre regional, por servicio:**
  - Pedidos y facturación (BD transaccional): **respaldo y restauración** con PITR y *replicación de respaldos automatizados* a `us-east-2` (RPO ≤ 15 min). La infraestructura de destino se crea con OpenTofu (mismo código, otra variable de región) para cumplir RTO ≤ 1 h.
  - Rastreo: respaldo y restauración (RTO ≤ 4 h / RPO ≤ 1 h).
  - Documentos: **S3 versionado + replicación entre regiones** (S3 RTC, RPO ≤ 15 min).

## Consecuencias

- (+) Costo de DR bajo (~5–10 % del total).
- (+) Cubre las fallas más probables (nodo, zona) casi sin interrupción.
- (−) Ante pérdida de la región, el servicio estará caído hasta 1 h; se acepta porque el SLO mensual (43 min de presupuesto) igualmente se rompería, y el evento es raro.
- (−) La restauración depende de que el runbook y la IaC estén al día.

## Cumplimiento

- **Simulacro trimestral:** restaurar la BD en `us-east-2` desde la copia replicada y medir RTO/RPO reales.
- **Prueba de caos:** forzar failover de RDS (`reboot --force-failover`) y apagar un nodo de aplicación (Tarea 2); el SLO de pedidos no debe romperse.
- Alarma si la última copia replicada tiene más de 15 min de antigüedad.
