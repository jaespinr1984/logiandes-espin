# Capa de datos de LogiAndes (Tarea 3)

**Ruta A · Patroni + etcd (3 nodos)**, desplegada con Docker Compose en el PC de desarrollo.
Cada contenedor representa una VM de la subred de datos de la Tarea 2 y conserva su direccionamiento.

| Componente | Contenedor | IP | Red |
|---|---|---|---|
| HAProxy (rw 5000 / ro 5001 / stats 7000) | haproxy | 10.0.21.10 y 10.0.11.5 | datos y app |
| PostgreSQL 17 + Patroni | pg-1, pg-2, pg-3 | 10.0.21.11-13 | datos |
| etcd (consenso y bloqueo de líder) | etcd-1, etcd-2, etcd-3 | 10.0.21.21-23 | datos |
| MinIO provisional (repositorio pgBackRest) | minio | 10.0.21.30 | datos |
| Cliente / generador de carga | cliente | 10.0.11.20 | app |

- `red-datos` (10.0.21.0/24) es **interna**: sin salida a Internet, igual que la subred de datos de la Tarea 2.
- Las aplicaciones solo llegan a PostgreSQL a través de HAProxy; `pg_hba.conf` exige TLS (`hostssl`) y `scram-sha-256`, y rechaza todo lo demás.
- Los secretos viven en `.env` (no se sube a Git). En el repositorio solo está `.env.example`.

## Archivos

| Archivo | Para qué sirve |
|---|---|
| `docker-compose.yml` | Define los 10 contenedores, las redes y los volúmenes |
| `imagen/` | Imagen PostgreSQL 17 + Patroni + pgBackRest + cron |
| `patroni/patroni.yml` | Configuración del clúster, TLS, `pg_hba.conf` y archivado del WAL |
| `patroni/post-bootstrap.sh` | Crea el usuario `app`, la base `logiandes` y las tablas de prueba |
| `pgbackrest/pgbackrest.conf` | Repositorio S3 cifrado (AES-256) con retención |
| `haproxy/haproxy.cfg` | Punto de acceso rw (solo primario) y ro (réplicas) usando la API REST de Patroni |
| `scripts/carga.py` | Generador de carga: ids secuenciales y archivo con el último id confirmado |
| `scripts/medir.py` | Calcula RTO, RPO y latencia p95, y dibuja la gráfica |
| `scripts/restaurar-pitr.sh` | Restauración PITR en un contenedor aislado |
| `01-...05-*.sh` | Pasos de la práctica, en orden |

## Pasos (Git Bash, dentro de la carpeta `data`)

1. Abre Docker Desktop y espera a que diga *Engine running*.
2. Crea el archivo de secretos y cambia las claves:
   ```
   cp .env.example .env
   notepad .env
   ```
3. Levanta el clúster (la primera vez tarda unos minutos porque construye la imagen):
   ```
   ./01-levantar.sh
   ```
4. Respaldo completo inicial, diferencial y `pgbackrest info`:
   ```
   ./02-respaldo.sh
   ```
5. Prueba de acceso seguro (TLS, SCRAM, red de aplicación):
   ```
   ./03-acceso.sh
   ```
6. Experimento de conmutación por error, primero asíncrono y luego síncrono (unos 4 minutos cada uno):
   ```
   ./04-failover.sh asincrono
   ./04-failover.sh sincrono
   ```
7. Restauración PITR tras un borrado accidental:
   ```
   ./05-pitr.sh
   ```
8. Captura de HAProxy en el navegador: http://localhost:7000

Todas las salidas quedan en `../evidencias/`.

## Apagar

```
docker compose down
```
Para borrar también los datos y empezar de cero:
```
docker compose --profile pitr down -v
```

## Cambio de la Tarea 4: segundo repositorio (repo2)

`pgbackrest/pgbackrest.conf` tiene ahora un **repo2** en el clúster MinIO distribuido (`s3.datos.logiandes.local`, bucket `pg-backups`, cuenta `pgbackrest` sin permiso de borrado). El WAL se archiva en los dos repositorios durante la transición. Las credenciales de repo2 (`PGBACKREST_REPO2_*`) las agrega `../storage/05-respaldos.sh` a `data/.env`, y la CA del almacenamiento se monta desde `../storage/ca-publica`. Ver `../storage/README.md`.
