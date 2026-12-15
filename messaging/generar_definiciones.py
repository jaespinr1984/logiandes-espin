"""
Genera messaging/definiciones.json: TODA la topología de RabbitMQ como código
(vhost, usuarios por servicio, permisos, exchanges, colas de quórum, bindings y políticas).

Uso (solo si cambias algo aquí; el JSON ya viene generado):
    python messaging/generar_definiciones.py

Solo usa la librería estándar de Python.
"""
import base64
import hashlib
import json
import os

VHOST = "logiandes"

# Exchanges
EVENTOS = "logiandes.eventos"        # topic: hechos que ya ocurrieron (PedidoCreado, CreditoReservado...)
COMANDOS = "logiandes.comandos"      # topic: órdenes del orquestador (ReservarCredito, AsignarVehiculo...)
REINTENTOS = "logiandes.reintentos"  # direct: envía a las colas de espera (5 s, 30 s, 2 min)
DLX = "logiandes.dlx"                # direct: dead letter exchange -> una DLQ por dominio

ESPERAS = {"5s": 5_000, "30s": 30_000, "2m": 120_000}

# dominio -> (exchange del que lee, claves de enrutamiento, exchanges en los que publica)
DOMINIOS = {
    "pedidos":        (COMANDOS, ["pedidos.*"],                                  [EVENTOS]),
    "orquestador":    (EVENTOS,  ["pedido.#", "credito.#", "vehiculo.#"],       [COMANDOS]),
    "facturacion":    (COMANDOS, ["facturacion.*"],                              [EVENTOS]),
    "rastreo":        (COMANDOS, ["rastreo.*"],                                  [EVENTOS]),
    "notificaciones": (EVENTOS,  ["pedido.confirmado", "pedido.cancelado"],     []),
}


def hash_password(usuario: str, password: str) -> str:
    """Formato rabbit_password_hashing_sha256: base64(sal(4 bytes) + sha256(sal + password))."""
    sal = hashlib.sha256(usuario.encode()).digest()[:4]  # sal fija -> salida reproducible
    return base64.b64encode(sal + hashlib.sha256(sal + password.encode()).digest()).decode()


def regex_exacto(nombres):
    return "^$" if not nombres else "^(" + "|".join(n.replace(".", r"\.") for n in nombres) + ")$"


def generar():
    d = {
        "rabbitmq_version": "4.1",
        "vhosts": [{"name": VHOST}],
        "users": [], "permissions": [], "exchanges": [],
        "queues": [], "bindings": [], "policies": [],
    }

    # Admin (creado por RABBITMQ_DEFAULT_USER) necesita permisos en el vhost para la consola
    d["permissions"].append({"user": "admin", "vhost": VHOST,
                             "configure": ".*", "write": ".*", "read": ".*"})

    for ex, tipo in [(EVENTOS, "topic"), (COMANDOS, "topic"), (REINTENTOS, "direct"), (DLX, "direct")]:
        d["exchanges"].append({"name": ex, "vhost": VHOST, "type": tipo, "durable": True,
                               "auto_delete": False, "internal": False, "arguments": {}})

    for dom, (origen, claves, publica_en) in DOMINIOS.items():
        cola = f"q.{dom}"

        # 1) Usuario por servicio con permisos mínimos:
        #    configure ^$  -> no puede crear ni borrar nada (la topología la define este archivo)
        #    write         -> solo los exchanges donde publica + reintentos
        #    read          -> solo su propia cola
        password = os.environ.get(f"PASS_{dom.upper()}", f"{dom}-secreto")
        d["users"].append({"name": dom, "password_hash": hash_password(dom, password),
                           "hashing_algorithm": "rabbit_password_hashing_sha256",
                           "tags": [], "limits": {}})
        d["permissions"].append({"user": dom, "vhost": VHOST, "configure": "^$",
                                 "write": regex_exacto(publica_en + [REINTENTOS]),
                                 "read": regex_exacto([cola])})

        # 2) Cola de negocio (quórum) con su DLX
        d["queues"].append({"name": cola, "vhost": VHOST, "durable": True, "auto_delete": False,
                            "arguments": {
                                "x-queue-type": "quorum",
                                "x-dead-letter-exchange": DLX,
                                "x-dead-letter-routing-key": dom,
                                "x-dead-letter-strategy": "at-least-once",
                                "x-overflow": "reject-publish"}})
        for clave in claves:
            d["bindings"].append({"source": origen, "vhost": VHOST, "destination": cola,
                                  "destination_type": "queue", "routing_key": clave, "arguments": {}})

        # 3) Colas de reintento con TTL creciente: al expirar el mensaje vuelve a la cola de negocio
        for nombre, ttl in ESPERAS.items():
            cola_r = f"q.{dom}.reintento.{nombre}"
            d["queues"].append({"name": cola_r, "vhost": VHOST, "durable": True, "auto_delete": False,
                                "arguments": {
                                    "x-queue-type": "quorum",
                                    "x-message-ttl": ttl,
                                    "x-dead-letter-exchange": "",      # exchange por defecto
                                    "x-dead-letter-routing-key": cola,  # -> vuelve a q.<dominio>
                                    "x-dead-letter-strategy": "at-least-once",
                                    "x-overflow": "reject-publish"}})
            d["bindings"].append({"source": REINTENTOS, "vhost": VHOST, "destination": cola_r,
                                  "destination_type": "queue", "routing_key": f"{dom}.{nombre}",
                                  "arguments": {}})

        # 4) DLQ del dominio
        dlq = f"q.{dom}.dlq"
        d["queues"].append({"name": dlq, "vhost": VHOST, "durable": True, "auto_delete": False,
                            "arguments": {"x-queue-type": "quorum"}})
        d["bindings"].append({"source": DLX, "vhost": VHOST, "destination": dlq,
                              "destination_type": "queue", "routing_key": dom, "arguments": {}})

    # Políticas
    d["policies"].append({
        "vhost": VHOST, "name": "limite-entregas", "pattern": r"^q\.[a-z]+$",
        "apply-to": "quorum_queues", "priority": 10,
        # tras 5 entregas fallidas (p. ej. el consumidor se cae siempre con ese mensaje) -> DLQ
        "definition": {"delivery-limit": 5}})
    d["policies"].append({
        "vhost": VHOST, "name": "retencion-dlq", "pattern": r"\.dlq$",
        "apply-to": "quorum_queues", "priority": 10,
        "definition": {"max-length": 100000, "overflow": "reject-publish"}})
    return d


if __name__ == "__main__":
    carpeta = os.path.dirname(os.path.abspath(__file__))
    d = generar()
    with open(os.path.join(carpeta, "definiciones.json"), "w", encoding="utf-8") as f:
        json.dump(d, f, indent=2, ensure_ascii=False)
    # Tarea 6 (Kubernetes): solo la topología, SIN usuarios ni hashes de contraseñas.
    # Los usuarios los crea el Job rabbitmq-init con contraseñas aleatorias del Secret.
    topologia = {k: v for k, v in d.items() if k not in ("users", "permissions")}
    with open(os.path.join(carpeta, "definiciones-topologia.json"), "w", encoding="utf-8") as f:
        json.dump(topologia, f, indent=2, ensure_ascii=False)
    print("Escritos definiciones.json y definiciones-topologia.json")
