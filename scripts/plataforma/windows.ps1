$o = Get-CimInstance Win32_OperatingSystem
$c = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation | Where-Object Name -eq '_Total'
$m = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
'{0} libre_MB={1} cpu={2} velocidad={3} paginas_s={4}' -f (Get-Date -Format HH:mm:ss), [int]($o.FreePhysicalMemory/1024), $c.PercentProcessorTime, $c.PercentProcessorPerformance, $m.PagesPersec
