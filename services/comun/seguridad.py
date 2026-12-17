"""
Validación de JWT emitidos por Keycloak (Tarea 6).

Comprueba: firma (con las claves públicas del JWKS del realm), emisor (iss),
audiencia (aud), caducidad (exp) y, en cada endpoint, el rol requerido.

Variables de entorno:
  AUTH_REQUERIDA  "true" para exigir token (en docker-compose de la Tarea 5 queda en "false")
  JWKS_URL        p. ej. http://keycloak:8080/realms/logiandes/protocol/openid-connect/certs
  OIDC_ISSUER     p. ej. https://auth.logiandes.local/realms/logiandes
  OIDC_AUDIENCE   p. ej. api-pedidos
"""
import functools
import logging
import os

import jwt
from flask import g, jsonify, request

log = logging.getLogger("seguridad")

AUTH_REQUERIDA = os.environ.get("AUTH_REQUERIDA", "false").lower() == "true"
JWKS_URL = os.environ.get("JWKS_URL", "")
ISSUER = os.environ.get("OIDC_ISSUER", "")
AUDIENCE = os.environ.get("OIDC_AUDIENCE", "api-pedidos")

_jwks = jwt.PyJWKClient(JWKS_URL, cache_keys=True, lifespan=3600, timeout=5) if AUTH_REQUERIDA else None


def precargar_claves(intentos=3):
    """Descarga el JWKS al arrancar, para que la primera solicitud de un Pod nuevo no tenga que esperarlo.
    Si Keycloak no responde, el servicio arranca igual y lo pedirá después. Una clave rotada (kid
    desconocido) fuerza una descarga nueva, por eso la caché puede durar 1 h."""
    for _ in range(intentos if AUTH_REQUERIDA else 0):
        try:
            _jwks.get_signing_keys()
            return
        except Exception as e:  # noqa: BLE001
            log.warning("JWKS no disponible al arrancar: %s", e)


def _ip():
    return request.headers.get("X-Forwarded-For", request.remote_addr)


def _rechazar(codigo, motivo):
    log.warning("%d %s %s ip=%s request_id=%s motivo=%s", codigo, request.method, request.path,
                _ip(), request.headers.get("X-Request-ID", "-"), motivo)
    cuerpo = jsonify(error="no autenticado" if codigo == 401 else "prohibido", motivo=motivo)
    if codigo == 401:
        return cuerpo, 401, {"WWW-Authenticate": 'Bearer realm="logiandes", error="invalid_token"'}
    return cuerpo, codigo


def validar_token(token):
    """Devuelve los claims si el token es válido; lanza jwt.PyJWTError si no lo es."""
    clave = _jwks.get_signing_key_from_jwt(token).key           # firma: clave del JWKS según el "kid"
    return jwt.decode(
        token, clave, algorithms=["RS256"],
        audience=AUDIENCE, issuer=ISSUER,                         # aud e iss
        options={"require": ["exp", "iat", "iss", "aud"]},        # exp obligatorio y verificado
        leeway=5,
    )


def roles_de(claims):
    return set(claims.get("realm_access", {}).get("roles", []))


def requiere_rol(*roles_permitidos):
    """Decorador Flask: 401 sin token o token inválido; 403 si falta el rol."""
    def decorador(funcion):
        @functools.wraps(funcion)
        def envoltura(*args, **kwargs):
            if not AUTH_REQUERIDA:
                return funcion(*args, **kwargs)
            cabecera = request.headers.get("Authorization", "")
            if not cabecera.startswith("Bearer "):
                return _rechazar(401, "falta cabecera Authorization: Bearer")
            try:
                claims = validar_token(cabecera[7:])
            except jwt.ExpiredSignatureError:
                return _rechazar(401, "token caducado (exp)")
            except jwt.InvalidAudienceError:
                return _rechazar(401, "audiencia incorrecta (aud)")
            except jwt.InvalidIssuerError:
                return _rechazar(401, "emisor incorrecto (iss)")
            except jwt.InvalidSignatureError:
                return _rechazar(401, "firma inválida")
            except jwt.PyJWTError as e:
                return _rechazar(401, f"token inválido: {type(e).__name__}")
            roles = roles_de(claims)
            if not roles & set(roles_permitidos):
                return _rechazar(403, f"rol insuficiente: tiene {sorted(roles & {'cliente-corporativo', 'despachador', 'auditor'})}, "
                                      f"requiere uno de {list(roles_permitidos)}")
            g.claims = claims
            log.info("200 %s %s cliente=%s roles=%s", request.method, request.path,
                     claims.get("azp"), sorted(roles & {"cliente-corporativo", "despachador", "auditor"}))
            return funcion(*args, **kwargs)
        return envoltura
    return decorador
