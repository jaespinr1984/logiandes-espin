# Documento de arquitectura · Plataforma logística LogiAndes

**Entregable 1 del proyecto integrador · Tarea 1**
Autor: Jorge Espín · Fecha: 2026-11-28 · Versión 1.0
Repositorio: `https://github.com/<usuario>/logiandes-espin` *(reemplazar por el enlace real)*

---

## 1. Resumen del caso y alcance

**Problema.** LogiAndes es una empresa de logística que hoy en día necesita una plataforma en la nube para que sus clientes corporativos creen pedidos y consulten su estado, los operadores de despacho asignen rutas y los conductores reporten ubicación y entregas. La plataforma debe emitir comprobantes electrónicos ante el SRI, cobrar mediante una pasarela de pagos y calcular rutas con un proveedor de mapas.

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
