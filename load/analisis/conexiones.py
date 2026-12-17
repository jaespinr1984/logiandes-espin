"""Abre N conexiones TLS nuevas con el borde y cuenta las que no se establecen en 4 s.
Uso: conexiones.py <N>   (el nombre api.logiandes.local lo resuelve --add-host)"""
import concurrent.futures as cf
import socket
import ssl
import sys

ctx = ssl.create_default_context()
ctx.check_hostname, ctx.verify_mode = False, ssl.CERT_NONE       # aquí solo se mide si la conexión se abre


def abrir(_):
    try:
        with socket.create_connection(("api.logiandes.local", 443), timeout=4) as s:
            with ctx.wrap_socket(s, server_hostname="api.logiandes.local"):
                return 0
    except Exception:  # noqa: BLE001
        return 1


with cf.ThreadPoolExecutor(10) as ex:
    print(sum(ex.map(abrir, range(int(sys.argv[1])))))
