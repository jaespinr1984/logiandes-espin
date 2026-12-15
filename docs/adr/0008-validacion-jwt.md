# ADR 0008 · Dónde se valida el JWT: en el servicio de pedidos

- **Estado:** Aceptado · **Fecha:** 2026-12 · **Relacionados:** ADR 0007, ADR 0009

## Contexto
Las API deben exigir un JWT de Keycloak válido, verificando **firma (JWKS), emisor, audiencia,
caducidad y rol**. El enunciado permite hacerlo en el gateway o en cada servicio.

## Opciones
| Opción | A favor | En contra |
|---|---|---|
| Gateway (Kong/APISIX con plugin JWT/OIDC) | Un único punto | Se eligió Nginx + ModSecurity (mejor WAF); Nginx OSS no valida JWT |
| oauth2-proxy delante de Nginx | Sin tocar código | Un componente más; pensado para sesiones de navegador más que para M2M; los roles por endpoint quedan lejos del código |
| **En el servicio (elegida)** | Valida justo donde está la regla de negocio (qué rol puede crear o leer); defensa en profundidad: aunque alguien llegue por dentro de la malla, el servicio igual exige token | Hay que repetir la validación en cada servicio que exponga API (hoy solo pedidos) |

## Decisión
Validar en el **servicio de pedidos** con PyJWT (`services/comun/seguridad.py`):
- firma RS256 con la clave del **JWKS** del realm (caché de 5 min, rotación por `kid`);
- `iss = https://auth.logiandes.local/realms/logiandes`, `aud = api-pedidos`, `exp` obligatorio;
- rol por endpoint: crear → `cliente-corporativo` o `despachador`; leer → además `auditor`;
- 401 (sin token, firma, iss, aud, exp) y 403 (rol), con el motivo registrado en el log.

El borde sigue aportando TLS, WAF y límite de tasa; la malla garantiza que solo el gateway llegue a pedidos.

## Consecuencias
- (+) Las reglas de autorización viven junto al código que protegen y se prueban unitariamente.
- (+) Si la Tarea 7 añade servicios con API, reutilizan `comun/seguridad.py`.
- (−) La API pública depende de que Keycloak esté disponible para refrescar el JWKS (mitigado con caché).
