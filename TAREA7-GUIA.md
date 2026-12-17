# Tarea 7 · Guía de ejecución

**Antes de empezar:** Docker Desktop abierto, el clúster de la Tarea 6 funcionando y el portátil **enchufado y sin
suspensión** (las pruebas duran unas 2 h 30 min). Cierra lo que no uses. Comprueba que todo está en marcha:

```bash
./k8s/scripts/estado.sh
```

## Ejecutar todo
En la misma terminal (MSYS2 / Git Bash) que usaste en la Tarea 6, desde la carpeta del repositorio:

```bash
./scaling/scripts/todo.sh
```

Para dejarlo sin supervisión usa `./scaling/scripts/noche.sh`, que reintenta solo si un paso falla.

Si algo falla o cierras la terminal, vuelve a lanzar el mismo comando: continúa desde el último paso terminado.

| Paso | Qué hace | Tiempo aprox. |
|---|---|---|
| 01-instalar | metrics-server, Prometheus, Grafana, Prometheus Adapter, KEDA | 10 min |
| 02-servicios | Imagen `t7`; requests, limits y tres sondas | 5 min |
| 03-cliente-carga | Cliente de Keycloak para k6 | 1 min |
| 04-dimensionar | Mide el consumo y **reescribe los requests** en `k8s/base/30-servicios.yaml` | 9 min |
| 05 y 06 | Aplica HPA y KEDA; guarda la evidencia de las métricas | 3 min |
| 07-arranque-frio | Escalado a cero: un pedido con los consumidores en 0 | 2 min |
| 08-prueba ×4 | Rampa, pico, sostenida y pico tras el ajuste | 1 h 50 min |

Durante las pruebas el script amplía el límite de 10 solicitudes/s por IP del borde, porque k6 usa una sola IP, y lo
restaura al terminar cada una. Si la terminal se cierra a la fuerza, restáuralo con `./k8s/scripts/actualizar-waf.sh`.

## Ver el tablero (opcional, para capturas)
```bash
kubectl -n monitoreo port-forward svc/kps-grafana 3000:80
```
Abre http://localhost:3000, usuario `admin` y la clave de `.secretos/grafana.env`. Tablero: *LogiAndes · Escalado automático*.

## Subir los resultados
```bash
git add -A
git status          # comprueba que NO aparezca .secretos/
git commit -m "Tarea 7: escalado automático con HPA, Prometheus Adapter y KEDA, y pruebas de carga"
git push
```
La etiqueta `entregable-7` se crea al final, cuando el ADR 0008 y el informe tengan los resultados:
```bash
git tag entregable-7 && git push origin entregable-7
```

## Si algo falla
| Síntoma | Qué hacer |
|---|---|
| `docker build` falla o Pods en `ImagePullBackOff` | Revisa internet y vuelve a lanzar `todo.sh` |
| La métrica personalizada no llega (paso 06) | Espera 1 min y repite; si sigue, `kubectl -n monitoreo logs deploy/adaptador-prometheus-adapter` |
| `ScaledObject` no queda *Ready* | `kubectl -n logiandes describe scaledobject facturacion` |
| Pods en `Pending` | Es un resultado válido (límite del nodo): no lo corrijas, queda registrado |
| Muchos reinicios o el equipo se congela | Baja la carga: `BASE=5 ./scaling/scripts/todo.sh de-nuevo` (la base por defecto es 8) y documéntalo |

## Volver al estado normal
```bash
kubectl -n logiandes delete hpa api-pedidos; kubectl -n logiandes delete scaledobject --all
./scaling/scripts/03-cliente-carga.sh borrar
```
Las pruebas 6 y 7 de `k8s/pruebas/seguridad.sh` (Tarea 6) necesitan facturación y notificaciones con al menos 1 réplica:
ejecútalas después de quitar los ScaledObjects y hacer
`kubectl -n logiandes scale deploy/facturacion deploy/notificaciones --replicas=1`.
