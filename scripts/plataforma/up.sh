#!/usr/bin/env bash
# Levanta TODA la plataforma y mide cada paso. Si se interrumpe, al repetirlo continúa donde quedó.
# Uso: make up      (o ./scripts/plataforma/up.sh)
set -euo pipefail
. "$(dirname "$0")/comun.sh"
touch "$PASOS" "$TIEMPOS"
exec > >(tee -a "$SECRETOS/pf-up.log") 2>&1
trap 'c=$?; if [ $c = 0 ]; then echo "FIN-OK $(date)"; else echo "FIN-ERROR código $c $(date)"; fi; sleep 1' EXIT

# medir <nombre> <comando...>: ejecuta el paso una sola vez y anota su duración
medir() {
  local n="$1" a b; shift
  if grep -qxF "$n" "$PASOS"; then ok "ya hecho: $n"; return; fi
  paso "$n · $(date +%H:%M:%S)"
  a=$(date +%s); "$@"; b=$(date +%s)
  echo "$n" >> "$PASOS"; echo "$n;$((b - a))" >> "$TIEMPOS"
  ok "$n: $((b - a)) s"
}

requisitos() {
  docker info --format 'Docker: {{.NCPU}} CPU, {{.MemTotal}} bytes' || { error "abre Docker Desktop"; exit 1; }
  bash "$RAIZ/scripts/plataforma/api-local.sh"
  if [ -s "$SECRETOS/kubeconfig" ]; then export KUBECONFIG="$SECRETOS/kubeconfig"; else unset KUBECONFIG; fi
  kubectl config current-context >/dev/null 2>&1 || kubectl config use-context docker-desktop
  [ "$(kubectl config current-context)" = docker-desktop ] || { error "el contexto de kubectl no es docker-desktop"; exit 1; }
  kubectl wait --for=condition=Ready nodes --all --timeout=300s
  local n; n=$(kubectl get nodes --no-headers | grep -c ' Ready')
  [ "$n" -ge "$NODOS_MIN" ] || { error "hay $n nodo(s) y se necesitan $NODOS_MIN: Docker Desktop > Settings > Kubernetes > kind > Nodes"; exit 1; }
  docker network inspect kind >/dev/null || { error "no existe la red 'kind'"; exit 1; }
}

nodos() {   # cada nodo representa una zona; el plano de control también ejecuta cargas (laboratorio)
  local z=a n
  kubectl taint nodes --all node-role.kubernetes.io/control-plane- 2>/dev/null || true
  for n in $(kubectl get nodes -o name); do
    kubectl label --overwrite "$n" "topology.kubernetes.io/zone=zona-$z"; z=$(echo "$z" | tr 'a-y' 'b-z')
  done
}

secretos_datos() {   # genera data/.env y storage/.env una sola vez (ambos fuera de Git)
  local sub s3
  sub=$(docker network inspect kind --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' | tr ' ' '\n' | grep '\.' | head -1)
  [ -f "$RAIZ/storage/.env" ] || cat > "$RAIZ/storage/.env" <<ENV
MINIO_ROOT_USER=logiandes-admin
MINIO_ROOT_PASSWORD=$(aleatorio)
PGBACKREST_S3_SECRET=$(aleatorio)
PGBACKREST_EXPIRA_S3_SECRET=$(aleatorio)
DOCUMENTOS_S3_SECRET=$(aleatorio)
EVIDENCIAS_S3_SECRET=$(aleatorio)
AUDITORIA_S3_SECRET=$(aleatorio)
ENV
  s3=$(grep '^PGBACKREST_S3_SECRET=' "$RAIZ/storage/.env" | cut -d= -f2)
  if [ ! -f "$SECRETOS/credenciales.env" ]; then    # las mismas que usará k8s/scripts/01-secretos.sh
    { for v in POSTGRES_PASSWORD KEYCLOAK_DB_PASSWORD KEYCLOAK_ADMIN_PASSWORD RABBITMQ_COOKIE RABBITMQ_ADMIN_PASS \
        PASS_PEDIDOS PASS_ORQUESTADOR PASS_FACTURACION PASS_RASTREO PASS_NOTIFICACIONES; do echo "$v=$(aleatorio)"; done
    } > "$SECRETOS/credenciales.env"
  fi
  # shellcheck disable=SC1091
  . "$SECRETOS/credenciales.env"
  [ -f "$RAIZ/data/.env" ] || cat > "$RAIZ/data/.env" <<ENV
PG_SUPERUSER_PASSWORD=$(aleatorio)
PG_REPLICATION_PASSWORD=$(aleatorio)
APP_PASSWORD=$(aleatorio)
LOGIANDES_DB_PASSWORD=$POSTGRES_PASSWORD
KEYCLOAK_DB_PASSWORD=$KEYCLOAK_DB_PASSWORD
PGBACKREST_S3_SECRET=$s3
PGBACKREST_CIPHER_PASS=$(aleatorio)
ENV
  sed -i '/^IP_BD_KIND=/d' "$RAIZ/data/.env"
  echo "IP_BD_KIND=$(echo "$sub" | cut -d. -f1-3).100" >> "$RAIZ/data/.env"
  grep IP_BD_KIND "$RAIZ/data/.env"
}

capa_datos() {
  bash "$RAIZ/data/01-levantar.sh"
  docker exec pg-1 cat /certs/ca.crt | tr -d '\r' > "$SECRETOS/bd-ca.crt"
}
capa_almacen() { bash "$RAIZ/storage/01-levantar.sh"; bash "$RAIZ/storage/07-aprovisionar.sh"; }
esquema() {
  bash "$RAIZ/data/07-parametros.sh"
  { echo "SET ROLE logiandes;"; cat "$RAIZ/db/init.sql"; } | sql_bd
  sql_bd -c "SELECT schemaname||'.'||tablename FROM pg_tables WHERE tableowner='logiandes' ORDER BY 1" < /dev/null
  bash "$RAIZ/data/06-respaldo-plataforma.sh"
}
malla() { if kubectl get ns linkerd >/dev/null 2>&1; then linkerd check; else bash "$RAIZ/k8s/scripts/00-linkerd.sh"; fi; }

encender() {   # tras reiniciar el PC: los contenedores de datos no arrancan solos y Vault queda sellado
  paso "Encendiendo datos y almacenamiento ya creados"
  if grep -q '^03 ' "$PASOS"; then
    (cd "$RAIZ/data" && docker compose up -d)
    for _ in $(seq 1 60); do [ -z "$(primario_bd)" ] || break; sleep 2; done
    [ -n "$(primario_bd)" ] || { error "Patroni no tiene primario"; exit 1; }
    ok "primario: $(primario_bd)"
  fi
  if grep -q '^04 ' "$PASOS"; then
    (cd "$RAIZ/storage" && docker compose up -d vault)
    # "vault status" termina con código 2 cuando está sellado: se guarda la salida en vez de encadenarla con una tubería
    local s=""
    for _ in $(seq 1 30); do s=$(docker exec vault vault status 2>/dev/null || true); case "$s" in *Sealed*) break;; esac; sleep 2; done
    if echo "$s" | grep -qE 'Sealed +true'; then bash "$RAIZ/storage/desellar-vault.sh"; fi
    s=$(docker exec vault vault status 2>/dev/null || true)
    echo "$s" | grep -qE 'Sealed +false' || { error "Vault sigue sellado: sin él no hay claves para MinIO"; exit 1; }
    (cd "$RAIZ/storage" && docker compose up -d && docker compose restart kes)
    for _ in $(seq 1 60); do docker exec cliente-s3 mc ready logiandes >/dev/null 2>&1 && break; sleep 3; done
    docker exec cliente-s3 mc ready logiandes || { error "MinIO no responde"; (cd "$RAIZ/storage" && docker compose logs --tail 5 kes minio1); exit 1; }
    ok "Vault desellado y MinIO encendido"
  fi
}

paso "LogiAndes · despliegue completo · $(date)"
requisitos
# Si el clúster de Kubernetes es nuevo, sus pasos anteriores ya no valen (los de datos y almacén, sí)
if ! kubectl get ns linkerd >/dev/null 2>&1; then sed -i -E '/^(01|06|07|08|09|1[0-4]) /d' "$PASOS" "$TIEMPOS"; fi
encender
medir "01 Nodos y zonas"                        nodos
medir "02 Secretos"                             secretos_datos
medir "03 PostgreSQL x3, etcd x3 y HAProxy"     capa_datos
medir "04 Vault, KES y MinIO x4"                capa_almacen
medir "05 Esquema y primer respaldo"            esquema
medir "06 Malla Linkerd"                        malla
medir "07 Secretos y certificados en Kubernetes" bash "$RAIZ/k8s/scripts/01-secretos.sh"
medir "08 RabbitMQ, Keycloak, servicios y borde" bash "$RAIZ/k8s/scripts/02-desplegar.sh"
bash "$RAIZ/scripts/plataforma/balanceador.sh"
medir "09 Clientes de Keycloak"                 bash "$RAIZ/k8s/scripts/03-clientes-keycloak.sh"
medir "10 Monitoreo, Adapter y KEDA"            bash "$RAIZ/scaling/scripts/01-instalar.sh"
medir "11 Cliente de pruebas"                   bash "$RAIZ/scaling/scripts/03-cliente-carga.sh"
medir "12 HPA y KEDA"                           bash "$RAIZ/scaling/scripts/05-autoescalado.sh" ajustada
medir "13 Observabilidad"                       bash "$RAIZ/scripts/plataforma/observabilidad.sh"
medir "14 Prueba de humo"                       bash "$RAIZ/scripts/plataforma/test.sh"

paso "Tiempo de despliegue"
{ echo "paso;segundos"; cat "$TIEMPOS"; awk -F';' '{s+=$2} END {print "TOTAL;" s}' "$TIEMPOS"; } | tee "$EVID/tiempos-despliegue.csv"
ok "Plataforma lista"
