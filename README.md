# logiandes-espin

Proyecto integrador **LogiAndes**: plataforma logística en la nube (AWS).
Autor: Jorge Espín.

## Cómo navegar
| Ruta | Contenido | Tarea |
|---|---|---|
| `docs/arquitectura.md` | Documento de arquitectura (fuente del PDF) | 1 |
| `docs/diagramas/workspace.dsl` | Diagramas C4 como código (Structurizr DSL) + PNG exportados | 1 |
| `docs/adr/` | Registros de decisiones (ADR 0001–0004) | 1 (0003 actualizado en 2, 0004 en 3) |
| `docs/revision-well-architected.md` | Revisión Well-Architected y registro de riesgos | 1 |
| `infra/` | Infraestructura como código con OpenTofu (módulos `network` y `compute`, entorno `dev`) | 2 |
| `scripts/` | Pruebas: monitor de failover y verificación de SSH | 2 |
| `docs/informe-tarea2.md` | Borrador del informe de la Tarea 2 (completar con evidencias) | 2 |
| `data/` | Capa de datos: Patroni + etcd + HAProxy + pgBackRest en Docker (Ruta A) y scripts de prueba | 3 |
| `evidencias/` | Salidas de las pruebas (failover, respaldos, PITR) | 3 |

## Inicio rápido de la infraestructura (Tarea 2)
Ver `infra/README.md`.

## Etiquetas
- `entregable-1`: Tarea 1
- `entregable-2`: Tarea 2
- `entregable-3`: Tarea 3
