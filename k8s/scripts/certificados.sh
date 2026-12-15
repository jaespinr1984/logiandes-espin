#!/bin/sh
# Se ejecuta DENTRO de un contenedor alpine (lo llama 01-secretos.sh): genera una CA propia y
# los certificados de RabbitMQ y del borde. Nada de esto se guarda en Git.
set -e
cd /out
apk add --no-cache openssl >/dev/null

if [ ! -f ca.crt ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=LogiAndes CA" \
    -keyout ca.key -out ca.crt \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash"
fi

emitir() {  # emitir <nombre> <SANs>
  openssl req -newkey rsa:2048 -nodes -subj "/CN=$1" -keyout "$1.key" -out "$1.csr"
  printf "basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid,issuer\nsubjectAltName=%s\n" "$2" > "$1.ext"
  openssl x509 -req -in "$1.csr" -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 -extfile "$1.ext" -out "$1.crt"
  rm -f "$1.csr" "$1.ext"
}
emitir rabbitmq "DNS:rabbitmq,DNS:rabbitmq.logiandes.svc.cluster.local,DNS:*.rabbitmq-headless.logiandes.svc.cluster.local"
emitir gateway  "DNS:api.logiandes.local,DNS:auth.logiandes.local"
chmod 644 ./*.crt ./*.key
echo "Certificados listos."
