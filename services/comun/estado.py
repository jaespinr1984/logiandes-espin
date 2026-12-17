"""Estado del proceso para las tres sondas de Kubernetes (Tarea 7).

  /salud/inicio  startupProbe    terminó de arrancar (una vez True, queda True)
  /salud/listo   readinessProbe  puede recibir trabajo AHORA (y no se está apagando)
  /salud/vida    livenessProbe   el proceso responde; NO mira PostgreSQL, RabbitMQ ni Keycloak:
                                 si una dependencia cae, reiniciar el Pod no la arregla.
Cada condición se anota cuando ocurre; la sonda solo lee memoria, nunca llama a servicios externos.
"""
import logging
import os
import signal
import threading
import time

log = logging.getLogger("estado")
_lock = threading.Lock()
_bd_lista = False
_consumidores = 0
_iniciado = False
drenando = threading.Event()
EXIGE_CONSUMIDOR = os.environ.get("SERVICIO") != "pedidos"   # la API acepta pedidos aunque RabbitMQ falle (outbox)


def bd_lista():
    global _bd_lista
    _bd_lista = True


def consumidor(delta):
    global _consumidores
    with _lock:
        _consumidores += delta


def _operativo():
    return _bd_lista and (_consumidores > 0 or not EXIGE_CONSUMIDOR)


def evaluar(ruta):
    """Devuelve (código HTTP, texto) para la ruta de salud pedida."""
    global _iniciado
    if ruta.startswith("/salud/inicio"):
        _iniciado = _iniciado or _operativo()
        return (200, "iniciado") if _iniciado else (503, "arrancando")
    if ruta.startswith("/salud/listo"):
        if drenando.is_set():
            return 503, "drenando"
        return (200, "listo") if _operativo() else (503, "no listo")
    return 200, "ok"                                          # /salud, /salud/vida


def cierre_ordenado(al_drenar=None):
    """SIGTERM (reducción de réplicas): deja de estar listo, deja de consumir, espera a que terminen
    las solicitudes en curso y a que el relevo vacíe el outbox, y sale."""
    espera = float(os.environ.get("ESPERA_CIERRE", "8"))

    def _cerrar():
        log.info("SIGTERM: drenando %.0f s", espera)
        drenando.set()
        if al_drenar:
            al_drenar()
        time.sleep(espera)
        log.info("Cierre ordenado completo")
        from . import trazas
        trazas.cerrar()
        os._exit(0)

    def _manejador(*_):
        if not drenando.is_set():
            threading.Thread(target=_cerrar, name="cierre", daemon=True).start()

    signal.signal(signal.SIGTERM, _manejador)
