import psycopg

def prueba(nombre, **kw):
    try:
        with psycopg.connect(connect_timeout=3, **kw) as c:
            fila = c.execute("SELECT ssl, version, inet_server_addr()::text FROM pg_stat_ssl WHERE pid = pg_backend_pid()").fetchone()
            print(f"[OK]       {nombre}: ssl={fila[0]} protocolo={fila[1]} servidor={fila[2]}")
    except Exception as e:
        print(f"[RECHAZADO] {nombre}: {type(e).__name__}: {str(e).strip().splitlines()[0]}")

prueba("App -> HAProxy rw (5000) con TLS verify-full", port=5000)
prueba("App -> HAProxy ro (5001) con TLS verify-full", port=5001)
prueba("App -> HAProxy sin TLS (sslmode=disable)", port=5000, sslmode="disable")
prueba("App -> HAProxy con clave incorrecta", port=5000, password="clave-mala")
prueba("App -> pg-1 directo 10.0.21.11:5432", host="10.0.21.11", port=5432, sslmode="require")
