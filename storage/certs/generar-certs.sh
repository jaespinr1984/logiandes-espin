#!/bin/bash
set -e
D=datos.logiandes.local
if [ -f /ca/ca.key ]; then
  echo "Certificados ya existen"
  exit 0
fi
openssl req -x509 -newkey rsa:3072 -nodes -days 825 -subj "/O=LogiAndes/CN=LogiAndes CA Almacenamiento" -keyout /ca/ca.key -out /ca/ca.crt
chmod 600 /ca/ca.key

emitir() {
  local dir=$1 cn=$2 san=$3 duenio=$4
  mkdir -p "$dir"
  openssl req -newkey rsa:2048 -nodes -subj "/O=LogiAndes/CN=$cn" -keyout "$dir/private.key" -out /tmp/x.csr
  {
    echo "basicConstraints=CA:FALSE"
    echo "keyUsage=digitalSignature,keyEncipherment"
    echo "extendedKeyUsage=serverAuth,clientAuth"
    if [ -n "$san" ]; then echo "subjectAltName=$san"; fi
  } > /tmp/x.ext
  openssl x509 -req -in /tmp/x.csr -CA /ca/ca.crt -CAkey /ca/ca.key -CAcreateserial -days 365 -extfile /tmp/x.ext -out "$dir/public.crt"
  chown -R "$duenio" "$dir"
  chmod 600 "$dir/private.key"
  chmod 644 "$dir/public.crt"
}

emitir /certs-minio/servidor "minio" "DNS:minio1.$D,DNS:minio2.$D,DNS:minio3.$D,DNS:minio4.$D,DNS:s3.$D,DNS:localhost,IP:10.0.21.31,IP:10.0.21.32,IP:10.0.21.33,IP:10.0.21.34,IP:127.0.0.1" 0:0
emitir /certs-minio/cliente-kes "minio-cliente-kes" "" 0:0
mkdir -p /certs-minio/servidor/CAs
cp /ca/ca.crt /certs-minio/servidor/CAs/ca.crt
cp /ca/ca.crt /certs-minio/ca.crt

emitir /certs-kes/servidor "kes" "DNS:kes.$D,DNS:localhost,IP:10.0.21.35,IP:127.0.0.1" 1000:1000
emitir /certs-kes/admin "kes-admin" "" 1000:1000
cp /ca/ca.crt /certs-kes/ca.crt

emitir /certs-vault/servidor "vault" "DNS:vault.$D,DNS:localhost,IP:10.0.21.36,IP:127.0.0.1" 100:1000
cp /ca/ca.crt /certs-vault/ca.crt

cp /ca/ca.crt /certs-publicos/ca.crt
chmod 644 /certs-minio/ca.crt /certs-kes/ca.crt /certs-vault/ca.crt /certs-publicos/ca.crt /certs-minio/servidor/CAs/ca.crt
identidad() {
  openssl x509 -in "$1" -noout -pubkey | openssl pkey -pubin -outform DER | sha256sum | cut -d" " -f1
}
{
  echo "MINIO_KES_IDENTITY=$(identidad /certs-minio/cliente-kes/public.crt)"
  echo "KES_ADMIN_IDENTITY=$(identidad /certs-kes/admin/public.crt)"
} > /certs-publicos/identidades.env
chmod 644 /certs-publicos/identidades.env
rm -f /tmp/x.csr /tmp/x.ext
echo "Certificados creados"
