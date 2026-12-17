#!/usr/bin/env bash
# Instala metrics-server, Prometheus + Grafana, Prometheus Adapter y KEDA, y el acceso de KEDA a RabbitMQ.
# Uso: ./scaling/scripts/01-instalar.sh     (se puede repetir sin problema)
set -euo pipefail
. "$(dirname "$0")/comun.sh"

paso "1/7 Helm"
mkdir -p "$RAIZ/.herramientas"
# Ruta estilo /c/Users/...: en el PATH, los dos puntos de C:/ se leerían como separador
export PATH="$(cd "$RAIZ/.herramientas" && pwd):$PATH"
if ! command -v helm >/dev/null 2>&1; then
  mkdir -p "$RAIZ/.herramientas"; V=v3.16.4
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) curl -sSfL --ssl-no-revoke -o "$RAIZ/.herramientas/helm.zip" "https://get.helm.sh/helm-$V-windows-amd64.zip"
      powershell.exe -NoProfile -Command "Expand-Archive -Force -LiteralPath '$RAIZ/.herramientas/helm.zip' -DestinationPath '$RAIZ/.herramientas/tmp'"
      mv "$RAIZ/.herramientas/tmp/windows-amd64/helm.exe" "$RAIZ/.herramientas/";;
    Darwin) curl -sSfL "https://get.helm.sh/helm-$V-darwin-$(uname -m | sed s/x86_64/amd64/).tar.gz" | tar xz -C "$RAIZ/.herramientas" --strip-components 1;;
    *) curl -sSfL "https://get.helm.sh/helm-$V-linux-amd64.tar.gz" | tar xz -C "$RAIZ/.herramientas" --strip-components 1;;
  esac
fi
helm version --short

paso "2/7 metrics-server (kubectl top y CPU del HPA)"
if ! kubectl -n kube-system get deploy metrics-server >/dev/null 2>&1; then
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.8.0/components.yaml
  # El kubelet de Docker Desktop usa un certificado autofirmado
  kubectl -n kube-system patch deploy metrics-server --type=json \
    -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
fi
kubectl -n kube-system rollout status deploy/metrics-server --timeout=180s

paso "3/7 Prometheus + Grafana (3-5 minutos la primera vez)"
kubectl create namespace monitoreo --dry-run=client -o yaml | kubectl apply -f -
if ! kubectl -n monitoreo get secret grafana-admin >/dev/null 2>&1; then
  CLAVE=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  echo "GRAFANA_ADMIN=$CLAVE" > "$SECRETOS/grafana.env"
  kubectl -n monitoreo create secret generic grafana-admin --from-literal=usuario=admin --from-literal=clave="$CLAVE"
fi
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack --version 96.3.0 \
  -n monitoreo -f "$RAIZ/scaling/valores/kube-prometheus-stack.yaml" --wait --timeout 15m
kubectl -n monitoreo create configmap tablero-logiandes --from-file="$RAIZ/scaling/monitoreo/tablero-grafana.json" \
  --dry-run=client -o yaml | kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -

paso "4/7 Prometheus Adapter"
helm upgrade --install adaptador oci://ghcr.io/prometheus-community/charts/prometheus-adapter --version 5.4.4 \
  -n monitoreo -f "$RAIZ/scaling/valores/prometheus-adapter.yaml" --wait --timeout 10m

paso "5/7 KEDA"
helm upgrade --install keda keda --repo https://kedacore.github.io/charts --version 2.21.1 \
  -n keda --create-namespace -f "$RAIZ/scaling/valores/keda.yaml" --wait --timeout 10m

paso "6/7 Usuario de solo lectura para KEDA en RabbitMQ"
if [ ! -f "$SECRETOS/keda.env" ]; then
  echo "KEDA_PASS=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')" > "$SECRETOS/keda.env"
fi
# shellcheck disable=SC1091
. "$SECRETOS/keda.env"
R="$K exec rabbitmq-0 -c rabbitmq -- rabbitmqctl -q"
$R add_user keda "$KEDA_PASS" 2>/dev/null || $R change_password keda "$KEDA_PASS"
$R set_user_tags keda monitoring
$R set_permissions -p logiandes keda '^$' '^$' '^$'
$K create secret generic keda-rabbitmq --from-literal=host=http://rabbitmq.logiandes.svc.cluster.local:15672/logiandes \
  --from-literal=usuario=keda --from-literal=clave="$KEDA_PASS" --dry-run=client -o yaml | kubectl apply -f -

paso "7/7 Monitores"
kubectl apply -f "$RAIZ/scaling/monitoreo/monitores.yaml"
kubectl top nodes || true
ok "Plataforma de escalado instalada"
