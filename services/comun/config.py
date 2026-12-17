"""Configuración común, leída de variables de entorno (ver docker-compose.yml)."""
import os

SERVICIO = os.environ["SERVICIO"]                 # pedidos | orquestador | facturacion | rastreo | notificaciones
ESQUEMA = SERVICIO                                # esquema de PostgreSQL del servicio

RABBIT_HOSTS = os.environ.get("RABBIT_HOSTS", "rabbitmq1,rabbitmq2,rabbitmq3").split(",")
RABBIT_PORT = int(os.environ.get("RABBIT_PORT", "5671"))   # puerto TLS
RABBIT_VHOST = os.environ.get("RABBIT_VHOST", "logiandes")
RABBIT_USER = os.environ.get("RABBIT_USER", SERVICIO)
RABBIT_PASS = os.environ.get("RABBIT_PASS", f"{SERVICIO}-secreto")
TLS_CA = os.environ.get("TLS_CA", "/tls/ca.pem")

DB_DSN = os.environ.get("DB_DSN", "postgresql://logiandes:logiandes@postgres:5432/logiandes")

PREFETCH = int(os.environ.get("PREFETCH", "20"))  # máximo de mensajes sin confirmar por consumidor
MAX_CONEXIONES = int(os.environ.get("MAX_CONEXIONES", "20"))  # pool de PostgreSQL por proceso
RELEVOS = int(os.environ.get("RELEVOS", "6"))     # hilos que publican el outbox en paralelo
CONSUMIDORES = int(os.environ.get("CONSUMIDORES", "4"))  # consumidores en paralelo por servicio

# Exchanges (ver messaging/definiciones.json)
EX_EVENTOS = "logiandes.eventos"
EX_COMANDOS = "logiandes.comandos"
EX_REINTENTOS = "logiandes.reintentos"

# Reintentos escalonados: 1.º a los 5 s, 2.º a los 30 s, 3.º a los 2 min; después -> DLQ
ESPERAS_REINTENTO = ["5s", "30s", "2m"]
