#!/bin/bash
set -e
cd /certs
if [ -f servidor.crt ]; then
  echo "Certificados ya existen"
  exit 0
fi
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=LogiAndes CA" -keyout ca.key -out ca.crt
openssl req -newkey rsa:2048 -nodes -subj "/CN=logiandes-datos" -keyout servidor.key -out servidor.csr
cat > san.ext <<SAN
subjectAltName=DNS:haproxy,DNS:pg-1,DNS:pg-2,DNS:pg-3,DNS:minio,DNS:localhost,IP:10.0.21.10,IP:10.0.21.11,IP:10.0.21.12,IP:10.0.21.13,IP:10.0.21.30,IP:10.0.11.5
SAN
openssl x509 -req -in servidor.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -extfile san.ext -out servidor.crt
mkdir -p minio
cp servidor.crt minio/public.crt
cp servidor.key minio/private.key
rm -f servidor.csr san.ext
chown 999:999 servidor.key servidor.crt ca.crt
chmod 600 servidor.key ca.key
chmod 644 servidor.crt ca.crt
echo "Certificados creados"
