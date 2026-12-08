D=datos.logiandes.local
for destino in minio1.$D:9000 minio2.$D:9000 minio3.$D:9000 minio4.$D:9000 kes.$D:7373 vault.$D:8200; do
  host=${destino%:*}
  echo "--- $destino"
  echo | timeout 10 openssl s_client -connect "$destino" -servername "$host" -CAfile /c/ca.crt -verify_return_error -brief 2>&1 | grep -E "Protocol version|Ciphersuite|Verification|Peer certificate|error" | grep -v "^$"
  if [ "$host" = "kes.$D" ]; then
    echo "(KES ademas exige certificado de cliente: mTLS. Sin certificado responde 'certificate required')"
  fi
done
echo
echo "--- Intento SIN TLS (HTTP plano) contra minio1:9000"
exec 3<>/dev/tcp/minio1.$D/9000
printf 'GET /minio/health/live HTTP/1.0\r\nHost: minio1\r\n\r\n' >&3
timeout 5 head -c 300 <&3
echo
