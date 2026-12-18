$n = 15
$a = @{}; Get-Process | ForEach-Object { $a[$_.Id] = $_.CPU }
Start-Sleep -Seconds $n
Get-Process | ForEach-Object { [pscustomobject]@{ Nombre = $_.ProcessName; Nucleos = [math]::Round(($_.CPU - $a[$_.Id]) / $n, 2); MB = [int]($_.WorkingSet64 / 1MB) } } |
  Group-Object Nombre | ForEach-Object { [pscustomobject]@{ Nombre = $_.Name; Nucleos = ($_.Group | Measure-Object Nucleos -Sum).Sum; MB = ($_.Group | Measure-Object MB -Sum).Sum } } | Set-Variable t
'Por procesador:'; $t | Sort-Object Nucleos -Descending | Select-Object -First 12 | ForEach-Object { '{0,-32} {1,6} nucleos {2,7} MB' -f $_.Nombre, $_.Nucleos, $_.MB }
'Por memoria:'; $t | Sort-Object MB -Descending | Select-Object -First 10 | ForEach-Object { '{0,-32} {1,6} nucleos {2,7} MB' -f $_.Nombre, $_.Nucleos, $_.MB }
