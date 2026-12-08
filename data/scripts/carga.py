import argparse
import csv
import time

import psycopg

p = argparse.ArgumentParser(description="Generador de carga LogiAndes: inserta ids secuenciales y anota el ultimo confirmado")
p.add_argument("--segundos", type=int, default=120)
p.add_argument("--tasa", type=int, default=50, help="escrituras por segundo objetivo")
p.add_argument("--salida", required=True, help="CSV con una fila por intento")
p.add_argument("--ack", required=True, help="archivo con el ultimo id confirmado")
a = p.parse_args()

pausa = 1.0 / a.tasa
fin = time.time() + a.segundos
siguiente_id = 1
conn = None

with open(a.salida, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["epoch", "id", "resultado", "latencia_ms", "detalle"])
    while time.time() < fin:
        inicio = time.time()
        try:
            if conn is None or conn.closed:
                conn = psycopg.connect(port=5000, connect_timeout=2, autocommit=True)
            conn.execute("INSERT INTO prueba_failover (id) VALUES (%s)", (siguiente_id,))
            lat = (time.time() - inicio) * 1000
            w.writerow([f"{time.time():.3f}", siguiente_id, "ok", f"{lat:.2f}", ""])
            with open(a.ack, "w") as fa:
                fa.write(str(siguiente_id))
            siguiente_id += 1
        except psycopg.errors.UniqueViolation:
            w.writerow([f"{time.time():.3f}", siguiente_id, "duplicado", "", "ya existia"])
            siguiente_id += 1
        except Exception as e:
            w.writerow([f"{time.time():.3f}", siguiente_id, "error", "", type(e).__name__])
            try:
                if conn is not None:
                    conn.close()
            except Exception:
                pass
            conn = None
            time.sleep(0.2)
        f.flush()
        espera = pausa - (time.time() - inicio)
        if espera > 0:
            time.sleep(espera)

print(f"Fin de la carga. Ultimo id confirmado: {siguiente_id - 1}")
