# Versión para Windows PowerShell de verificar.sh
# Uso (desde la raíz del repo):  .\pruebas\verificar.ps1
Set-Location (Join-Path $PSScriptRoot "..")

Write-Host "================ Colas en RabbitMQ (mensajes listos / sin ack) ================"
docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name type messages_ready messages_unacknowledged

Write-Host ""
Write-Host "================ Mensajes en DLQ ================"
docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name messages --no-table-headers | Select-String "\.dlq"

Write-Host ""
Write-Host "================ Tabla 1: verificación en PostgreSQL ================"
Get-Content -Raw pruebas\verificacion.sql | docker compose exec -T postgres psql -U logiandes -d logiandes -f -
