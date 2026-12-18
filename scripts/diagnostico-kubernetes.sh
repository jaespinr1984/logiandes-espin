#!/usr/bin/env bash
# Por qué no arranca Kubernetes. Solo lectura.   Uso: bash scripts/diagnostico-kubernetes.sh
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*"
cd "$(dirname "$0")/.." || exit 1
exec > >(tee .secretos/diagnostico-kubernetes.txt) 2>&1
date
for n in desktop-control-plane desktop-worker desktop-worker2; do
  echo "##### $n"
  docker exec "$n" sh -c '
    hostname -i; free -m | head -3; uptime
    echo "-- direcciones guardadas"; grep -rhoE "172\.18\.0\.[0-9]+" /etc/kubernetes /var/lib/kubelet/kubeadm-flags.env /kind/old-ipv4 2>/dev/null | sort | uniq -c
    echo "-- contenedores"; timeout 20 crictl ps -a 2>&1 | awk "{print \$1,\$4,\$5,\$6,\$7,\$8,\$9,\$10}" | head -14
    echo "-- kubelet"; systemctl is-active kubelet containerd; journalctl -u kubelet -n 12 --no-pager 2>/dev/null | cut -c1-260'
done
echo "##### etcd y API"
docker exec desktop-control-plane sh -c 'for c in etcd kube-apiserver; do echo "-- $c"; i=$(timeout 20 crictl ps -a --name "^$c$" -q | head -1); [ -n "$i" ] && crictl logs --tail 12 "$i" 2>&1 | cut -c1-260; done'
docker run --rm --pid host --privileged logiandes/servicios:pf5 sh -c 'grep -E "MemTotal|MemAvailable|SwapTotal|SwapFree" /proc/meminfo; cat /proc/loadavg; for f in cpu io memory; do head -1 /proc/pressure/$f; done'
timeout 40 kubectl get nodes -o wide
echo "FIN-DIAGNOSTICO $(date)"
