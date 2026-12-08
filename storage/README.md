# Almacenamiento de objetos de LogiAndes (Tarea 4)

Clúster **MinIO distribuido (4 nodos, 1 unidad cada uno, EC:2)** con **TLS** en todas las comunicaciones, **KES** como servicio de claves y **HashiCorp Vault** (persistente, Shamir 3 de 5) como almacén de claves. Se despliega con Docker Compose en la misma red de datos de la Tarea 3 (`logiandes-red-datos`, 10.0.21.0/24, interna).

| Componente | Contenedor | IP | Puerto |
|---|---|---|---|
| MinIO nodo 1..4 | minio1..minio4 | 10.0.21.31-34 | 9000 (S3, TLS) |
| KES (gestión de claves) | kes | 10.0.21.35 | 7373 (mTLS) |
| HashiCorp Vault | vault | 10.0.21.36 | 8200 (TLS) |
| Cliente `mc` (pruebas) | cliente-s3 | 10.0.21.37 | — |

Nombres DNS: `minioN.datos.logiandes.local`, `kes.datos.logiandes.local`, `vault.datos.logiandes.local` y `s3.datos.logiandes.local` (alias que apunta a los 4 nodos).

## Imágenes

En 2025 MinIO dejó de publicar imágenes en Docker Hub. Se usan las compilaciones comunitarias de Pigsty de los mismos proyectos (licencia AGPLv3), con versión fija: `pgsty/minio:RELEASE.2026-08-04T00-00-00Z` (la misma de la Tarea 3), `pgsty/kes:RELEASE.2026-10-26T00-00-00Z` y `pgsty/mc:RELEASE.2026-12-07T07-00-00Z`. Vault: `hashicorp/vault:2.2.2`.

## Archivos

| Archivo | Para qué sirve |
|---|---|
| `docker-compose.yml` | Clúster MinIO ×4, KES, Vault, cliente y generador de certificados |
| `certs/generar-certs.sh` | Crea la CA propia y los certificados de MinIO, KES (servidor y admin), Vault y el certificado cliente de MinIO para KES |
| `vault/vault.hcl` | Vault con almacenamiento `raft` persistente y TLS |
| `vault/politica-kes.hcl` | Política de Vault: KES solo puede tocar `kv/logiandes/*` |
| `kes/config.yml` | KES con Vault como almacén; MinIO solo puede crear/usar claves `clave-*`, no borrarlas |
| `politicas/*.json` | Políticas de mínimo privilegio por servicio |
| `01..06-*.sh` | Pasos de la práctica, en orden |
| `desellar-vault.sh` | Procedimiento de desellado (3 de 5 partes) |

No se versionan: `.env`, `secretos/` (claves de desellado, token raíz, AppRole) ni `ca-publica/`. Las claves privadas viven solo en volúmenes Docker.

## Pasos (Git Bash, dentro de la carpeta `storage`)

0. La capa de datos de la Tarea 3 debe estar levantada (`cd ../data && ./01-levantar.sh`).
1. Secretos:
   ```
   cp .env.example .env
   notepad .env
   ```
2. Levantar Vault, KES y MinIO: `./01-levantar.sh`
3. Tolerancia a fallas y TLS: `./02-tolerancia.sh`
4. Buckets, versionado, cuotas, cuentas y matriz de accesos: `./03-buckets-politicas.sh`
5. Cifrado SSE-KMS y rotación de claves: `./04-cifrado-rotacion.sh`
6. Respaldos de la Tarea 3 en `pg-backups` (repo2), verificación y restauración: `./05-respaldos.sh`
7. Desellado de Vault tras un reinicio: `./06-desellado.sh`

Todas las salidas quedan en `../evidencias/tarea4/`.

## Si reinicias el PC

Vault arranca **sellado**. Después de `docker compose up -d` ejecuta `./desellar-vault.sh`.

## Apagar / empezar de cero

```
docker compose down
docker compose down -v
```
El segundo borra también datos, claves y certificados; después borra `secretos/vault-init.txt` y `secretos/kes.env`.
