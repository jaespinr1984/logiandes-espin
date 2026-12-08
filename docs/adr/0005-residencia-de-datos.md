# ADR-0005: Residencia de documentos, evidencias y respaldos: esquema mixto con custodia propia de claves

**Estado:** Aceptado · **Fecha:** 2026-12-08 · **Relacionado con:** ADR-0002 (recuperación), ADR-0003 (modelo de despliegue)

## Contexto

- LogiAndes guarda tres tipos de datos en almacenamiento de objetos (inventario abajo). Los tres contienen **datos personales** (nombres, RUC/cédula, direcciones, firmas, fotos) protegidos por la **LOPDP** de Ecuador.
- La LOPDP (capítulo de transferencia internacional) permite enviar datos fuera del país solo a países con nivel de protección adecuado o con **garantías adecuadas** (cláusulas contractuales tipo, normas corporativas) y bajo la normativa de la Superintendencia de Protección de Datos Personales (SPDP). Estados Unidos no tiene declaratoria de adecuación: se necesitan cláusulas contractuales con el proveedor. **Validar con el área legal.**
- El SRI exige conservar comprobantes electrónicos **7 años**.
- ADR-0003 ubica la plataforma en AWS (Norteamérica): no existe región de AWS en Ecuador. Latencia Ecuador → `us-east-1/2` ≈ 80–100 ms, aceptable para el p95 < 400 ms.
- ADR-0002 pide una copia fuera del sitio con RPO ≤ 15 min y RTO ≤ 1 h para la BD, y documentos recuperables en ≤ 1 h.
- En la Tarea 4 las claves de cifrado quedan en **Vault, operado por LogiAndes**, no por el proveedor de nube.

## Inventario de datos

| Dato | Bucket | Clave KMS | Contiene datos personales | Retención | Ubicación propuesta |
|---|---|---|---|---|---|
| Guías y facturas (XML/PDF) | `documentos` (versionado) | `clave-documentos-2` (antes `clave-documentos`) | Sí (nombres, RUC, direcciones) | 7 años (normativa tributaria SRI) | Primaria en la región AWS de ADR-0003 + copia diaria cifrada en Ecuador |
| Fotos y firmas de entrega | `evidencias` | `clave-evidencias` | Sí (imagen y firma del receptor, ubicación) | 2 años (plazo de reclamos), luego borrado por ciclo de vida | Primaria en la región AWS; copia en Ecuador |
| Respaldos de PostgreSQL | `pg-backups` (versionado) | `clave-respaldos` + cifrado propio de pgBackRest | Sí (copia completa de la BD) | 2 respaldos completos + WAL; versiones antiguas 30 días | Primaria en la región AWS + copia en Ecuador (repositorio pgBackRest adicional) |
| Claves (Vault) | — | Clave raíz de Vault (Shamir 3 de 5) | No, pero dan acceso a todo lo anterior | Mientras exista un dato cifrado con ellas | Vault en la subred de datos; partes Shamir y snapshot cifrado de Vault en Ecuador |

## Alternativas consideradas

1. **Todo en Ecuador** (MinIO + Vault en un centro de datos o colocation local).
   - Ventajas: datos en el país; sin transferencia internacional; baja latencia para usuarios locales.
   - Desventajas: hay que operar hardware; para cumplir ADR-0002 hace falta un segundo sitio en Ecuador (costo alto); la aplicación en AWS tendría 80–100 ms extra en cada lectura de documento y tráfico de salida de AWS.
2. **Todo en la región de nube extranjera** (MinIO en EC2 en la región de ADR-0003, copia en otra región de AWS).
   - Ventajas: más simple y barato; misma latencia que la aplicación; un solo proveedor.
   - Desventajas: todas las copias fuera del país; si el proveedor o su jurisdicción bloquean el acceso, no queda copia local; depende totalmente de las cláusulas contractuales.
3. **Mixto (elegida):** datos en uso en la región AWS de ADR-0003, **copia de recuperación cifrada en Ecuador** y **claves bajo custodia de LogiAndes**.
   - Ventajas: la aplicación lee los documentos en la misma región (latencia baja); la copia en Ecuador sirve a la vez de copia fuera del sitio (ADR-0002) y de respaldo soberano; el proveedor de nube nunca tiene las claves (solo ve datos cifrados).
   - Desventajas: dos lugares que operar; costo de un almacenamiento en Ecuador (≈ 0,9 TB el primer año); sigue habiendo transferencia internacional, que requiere cláusulas contractuales y aviso a los titulares.

## Decisión

Adoptaremos el **esquema mixto**:

- Los buckets `documentos`, `evidencias` y `pg-backups` viven en el clúster MinIO distribuido de la subred de datos (10.0.21.0/24) en la región AWS de ADR-0003.
- Una copia diaria (replicación de bucket o `mc mirror`) de `documentos` y `evidencias`, y un repositorio pgBackRest adicional, se guardan en un proveedor ubicado en **Ecuador**. La copia viaja y se guarda cifrada.
- **Custodia de claves:** Vault y KES los opera LogiAndes. Las 5 partes Shamir para desellar Vault las guardan 5 personas de LogiAndes en Ecuador (se necesitan 3). El snapshot de Vault, cifrado, se guarda en Ecuador junto con la copia.

## Consecuencias

- (+) Cumple la conservación de 7 años y deja una copia en el país sin pagar latencia en el uso diario.
- (+) Aunque el proveedor de nube entregue los discos, no puede leer los datos sin las claves de Vault.
- (+) Resuelve la copia fuera del sitio de ADR-0002 sin depender de una segunda región de AWS.
- (−) Requiere contrato con cláusulas contractuales tipo con AWS y aviso de transferencia internacional en la política de privacidad.
- (−) Perder las claves equivale a perder los datos: el procedimiento de desellado y la copia del snapshot de Vault se prueban cada trimestre.
- (−) Más costo y operación (segundo almacenamiento en Ecuador).

## Cumplimiento

- `storage/04-cifrado-rotacion.sh` demuestra que todo objeto queda cifrado con una clave de Vault (`mc stat` muestra la clave).
- Simulacro trimestral: restaurar un respaldo y un documento desde la copia en Ecuador y medir RTO.
- Revisión anual con el área legal de las cláusulas contractuales y del registro de transferencias ante la SPDP.
- Si cambia la región de despliegue, se actualizan ADR-0003 y este ADR.
