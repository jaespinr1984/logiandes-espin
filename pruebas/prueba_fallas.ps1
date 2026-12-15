# Versión para Windows PowerShell de prueba_fallas.sh
# Uso (desde la raíz del repo):  .\pruebas\prueba_fallas.ps1
param([int]$Tasa = 50, [int]$Duracion = 300)
Set-Location (Join-Path $PSScriptRoot "..")
New-Item -ItemType Directory -Force pruebas\resultados | Out-Null
$Log = "pruebas\resultados\prueba-fallas-$(Get-Date -Format yyyyMMdd-HHmmss).log"
function Registrar($texto) { $l = "$(Get-Date -Format HH:mm:ss) | $texto"; Write-Host $l; Add-Content $Log $l }

Registrar "Inicio de la carga: $Tasa pedidos/s durante $Duracion s"
$carga = Start-Process -FilePath "docker" -NoNewWindow -PassThru `
  -ArgumentList "compose run --rm -T carga --tasa $Tasa --duracion $Duracion" `
  -RedirectStandardOutput "pruebas\resultados\carga-salida.log"

Start-Sleep 60
Registrar "FALLA (a): se DETIENE el consumidor de facturacion"
docker compose stop facturacion
Start-Sleep 70
Registrar "Se REINICIA el consumidor de facturacion"
docker compose start facturacion

Start-Sleep 30
Registrar "FALLA (b): se DETIENE el nodo rabbitmq2 del cluster"
docker compose stop rabbitmq2
docker compose exec -T rabbitmq1 rabbitmqctl cluster_status | Add-Content $Log
Start-Sleep 60
Registrar "Se REINCORPORA el nodo rabbitmq2"
docker compose start rabbitmq2

Registrar "Esperando a que termine la carga..."
$carga.WaitForExit()
Get-Content "pruebas\resultados\carga-salida.log" | Add-Content $Log
Get-Content "pruebas\resultados\carga-salida.log" | Select-String "RESUMEN CARGA"

Registrar "Carga terminada. Esperando 3 minutos para que se vacien colas, reintentos y outbox..."
Start-Sleep 180

Registrar "Verificacion final"
& .\pruebas\verificar.ps1 *>&1 | Tee-Object -FilePath $Log -Append
Registrar "Registro completo guardado en $Log"
