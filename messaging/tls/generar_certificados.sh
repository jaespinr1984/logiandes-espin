#!/bin/sh
# Genera una CA propia y un certificado de servidor para los 3 nodos RabbitMQ.
# Lo ejecuta automáticamente el contenedor "certificados" de docker-compose.
set -e
DESTINO=${1:-/tls}
cd "$DESTINO"

if [ -f servidor.pem ]; then
  echo "Certificados ya existen en $DESTINO, no se regeneran."
  exit 0
fi

command -v openssl >/dev/null 2>&1 || apk add --no-cache openssl >/dev/null

# 1) Autoridad certificadora (CA) de LogiAndes
openssl req -x509 -newkey rsa:2048 -nodes -days 825 \
  -subj "/CN=LogiAndes CA" -keyout ca.key -out ca.pem \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -addext "subjectKeyIdentifier=hash"

# 2) Certificado del servidor válido para los 3 nombres de nodo
openssl req -newkey rsa:2048 -nodes -subj "/CN=rabbitmq" \
  -keyout servidor.key -out servidor.csr

cat > ext.cnf <<EOF
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
subjectAltName=DNS:rabbitmq1,DNS:rabbitmq2,DNS:rabbitmq3,DNS:localhost
EOF

openssl x509 -req -in servidor.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
  -days 825 -extfile ext.cnf -out servidor.pem

rm -f servidor.csr ext.cnf
chmod 644 ca.pem servidor.pem servidor.key   # entorno de desarrollo: legibles por el usuario rabbitmq
chmod 600 ca.key
echo "Certificados generados en $DESTINO"
