#!/usr/bin/env bash
# Proyecto final: comprueba qué hay en el equipo y si los Pods pueden llegar a contenedores de fuera de Kubernetes.
# No borra ni cambia nada: solo crea un contenedor de prueba y lo elimina al terminar.
# Uso: ./scripts/diagnostico-integracion.sh
set -uo pipefail
. "$(dirname "$0")/../k8s/scripts/comun.sh"
export MSYS2_ARG_CONV_EXCL="*"
OUT="$SECRETOS/diagnostico-integracion.txt"          # carpeta fuera de Git
K="kubectl -n $NS"; IMG=logiandes/analisis:t7; P=prueba-integracion
limpiar() { docker rm -f $P >/dev/null 2>&1 || true; }
trap limpiar EXIT
desde_pod() {   # desde_pod <destino> <puerto>: 10 conexiones desde un Pod de la API
  $K exec deploy/pedidos -c pedidos -- python -c "
import socket,time
bien=0;t=[]
for i in range(10):
    try:
        a=time.time(); s=socket.create_connection(('$1',$2),3); s.sendall(b'GET / HTTP/1.0\r\n\r\n')
        bien+= s.recv(20).startswith(b'HTTP'); t.append((time.time()-a)*1000); s.close()
    except Exception as e: err=repr(e)
print('$1:$2 ->',bien,'de 10 bien;','mediana %.1f ms'%sorted(t)[len(t)//2] if t else err)" 2>&1 | tail -1
}
{
  echo "### $(date)"
  echo "### Herramientas"; for h in make tofu helm linkerd git; do printf '%s: ' $h; command -v $h || echo "no está"; done; ls "$RAIZ/.herramientas"
  docker version --format 'Docker {{.Server.Version}}'; docker compose version
  echo "### Contenedores"; docker ps -a --format '{{.Names}} | {{.Image}} | {{.Status}}'
  echo "### Redes"; docker network ls --format '{{.Name}} | {{.Driver}}'
  docker network ls -q | xargs docker network inspect --format '{{.Name}} {{range .IPAM.Config}}{{.Subnet}} {{end}}'
  echo "### Volúmenes"; docker volume ls -q | grep -E 'logiandes|datos|almacen' || echo "ninguno de LogiAndes"
  echo "### Imágenes"; docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | grep -E 'logiandes|minio|vault|kes|etcd|haproxy|postgres' 
  echo "### Estado del clúster"; kubectl get nodes -o wide; $K get pods; kubectl top nodes
  echo "### De un Pod a un contenedor de fuera"
  for red in $(docker network ls --format '{{.Name}}' | grep -E '^(kind|desktop.*|bridge)$'); do
    limpiar
    docker run -d --name $P --network "$red" $IMG python -m http.server 8099 >/dev/null 2>&1 || { echo "$red: no se pudo usar"; continue; }
    sleep 2; IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $P)
    printf 'red %s | ' "$red"; desde_pod "$IP" 8099
  done
  limpiar; docker run -d --name $P -p 127.0.0.1:8099:8099 $IMG python -m http.server 8099 >/dev/null; sleep 2
  printf 'puerto publicado en Windows | '; desde_pod host.docker.internal 8099
} 2>&1 | tee "$OUT"
ok "Listo"
