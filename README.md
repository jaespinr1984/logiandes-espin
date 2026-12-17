# logiandes-espin

Proyecto integrador **LogiAndes**: plataforma logística en la nube (AWS).
Autor: Jorge Espín.

## Cómo navegar
| Ruta | Contenido | Tarea |
|---|---|---|
| `docs/arquitectura.md` | Documento de arquitectura (fuente del PDF) | 1 |
| `docs/diagramas/workspace.dsl` | Diagramas C4 como código (Structurizr DSL) + PNG exportados | 1 |
| `docs/adr/` | Registros de decisiones (ADR 0001–0005) | 1 (0003 actualizado en 2 y 4, 0004 en 3, 0005 en 4) |
| `docs/revision-well-architected.md` | Revisión Well-Architected y registro de riesgos | 1 |
| `infra/` | Infraestructura como código con OpenTofu (módulos `network` y `compute`, entorno `dev`) | 2 |
| `scripts/` | Pruebas: monitor de failover y verificación de SSH | 2 |
| `docs/informe-tarea2.md` | Borrador del informe de la Tarea 2 (completar con evidencias) | 2 |
| `data/` | Capa de datos: Patroni + etcd + HAProxy + pgBackRest en Docker (Ruta A) y scripts de prueba | 3 |
| `evidencias/` | Salidas de las pruebas (failover, respaldos, PITR; `tarea4/` almacenamiento) | 3, 4 |
| `storage/` | Almacenamiento de objetos: MinIO distribuido ×4 con TLS, KES + Vault, políticas y scripts | 4 |
| `docs/adr/0005-residencia-de-datos.md` | Residencia de datos e inventario | 4 |
| `services/`, `messaging/` | Servicios y mensajería con RabbitMQ, outbox y SAGA (`TAREA5-GUIA.md`) | 5 |
| `k8s/` | Despliegue en Kubernetes con malla, WAF y Keycloak | 6 |
| `scaling/` | HPA, regla de Prometheus Adapter, ScaledObjects de KEDA y scripts (`TAREA7-GUIA.md`) | 7 |
| `load/` | Perfiles de k6, consultas PromQL, análisis y resultados | 7 |
| `docs/adr/0008-estrategia-de-escalado.md` | Estrategia de escalado automático | 7 |

## Inicio rápido de la infraestructura (Tarea 2)
Ver `infra/README.md`.

## Etiquetas
- `entregable-1`: Tarea 1
- `entregable-2`: Tarea 2
- `entregable-3`: Tarea 3
- `entregable-4`: Tarea 4
- `entregable-5`: Tarea 5
- `entregable-6`: Tarea 6
- `entregable-7`: Tarea 7
