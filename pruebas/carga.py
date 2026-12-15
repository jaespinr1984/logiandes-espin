"""
Generador de carga sostenida: crea pedidos a una tasa fija (por defecto 50/s durante 300 s).
Solo usa la librería estándar. Se ejecuta con:
    docker compose run --rm carga --tasa 50 --duracion 300

Mezcla de pedidos (para que la SAGA recorra todos los caminos):
  ~85 %  normales                         -> CONFIRMADO
  ~5 %   valor > 20 000 (sin cupo)        -> CANCELADO en T2 (C1)
  ~10 %  peso > 8 000 kg (sin vehículo)   -> CANCELADO en T3 (C2 + C1)
"""
import argparse
import concurrent.futures as cf
import json
import os
import random
import threading
import time
import urllib.request

URL = os.environ.get("URL_PEDIDOS", "http://localhost:8080/pedidos")
CIUDADES = ["Quito", "Guayaquil", "Cuenca", "Ambato", "Manta", "Loja", "Machala", "Ibarra"]

ok = errores = 0
lock = threading.Lock()


def pedido_aleatorio(i):
    r = random.random()
    peso = round(random.uniform(9000, 12000), 2) if r < 0.10 else round(random.uniform(5, 5000), 2)
    valor = round(random.uniform(21000, 30000), 2) if 0.10 <= r < 0.15 else round(random.uniform(50, 15000), 2)
    origen, destino = random.sample(CIUDADES, 2)
    return {"cliente": f"cliente-{i % 500:03d}", "origen": origen, "destino": destino,
            "peso_kg": peso, "valor": valor}


def enviar(i):
    global ok, errores
    req = urllib.request.Request(URL, data=json.dumps(pedido_aleatorio(i)).encode(),
                                 headers={"Content-Type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            exito = r.status == 201
    except Exception:  # noqa: BLE001
        exito = False
    with lock:
        if exito:
            ok += 1
        else:
            errores += 1


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--tasa", type=int, default=50, help="pedidos por segundo")
    p.add_argument("--duracion", type=int, default=300, help="segundos")
    a = p.parse_args()
    total = a.tasa * a.duracion
    print(f"Enviando {total} pedidos: {a.tasa}/s durante {a.duracion} s a {URL}", flush=True)

    inicio = time.time()
    with cf.ThreadPoolExecutor(max_workers=64) as pool:
        for i in range(total):
            objetivo = inicio + i / a.tasa              # ritmo constante
            espera = objetivo - time.time()
            if espera > 0:
                time.sleep(espera)
            pool.submit(enviar, i)
            if i and i % (a.tasa * 10) == 0:
                print(f"  t={int(time.time() - inicio):>3}s  enviados={i}  ok={ok}  errores={errores}", flush=True)

    dur = time.time() - inicio
    resumen = {"solicitados": total, "aceptados_201": ok, "errores": errores,
               "duracion_s": round(dur, 1), "tasa_real": round(total / dur, 1)}
    print("RESUMEN CARGA:", json.dumps(resumen), flush=True)
    os.makedirs("resultados", exist_ok=True)
    with open(f"resultados/carga-{time.strftime('%Y%m%d-%H%M%S')}.json", "w") as f:
        json.dump(resumen, f, indent=2)


if __name__ == "__main__":
    main()
