# ADR 0007 · Malla de servicios: Linkerd con mTLS estricto

- **Estado:** Aceptado · **Fecha:** 2026-12 · **Relacionados:** ADR 0006, Tarea 6, NIST SP 800-207

## Contexto
Los servicios de LogiAndes pasan a Kubernetes. Con un enfoque Zero Trust (NIST SP 800-207), la
red interna no da confianza: cada conexión debe estar **autenticada y cifrada**, y cada servicio
solo puede hablar con los que el diagrama C4 permite. El entorno es una laptop con Docker Desktop
(≈7 GB para contenedores) y en la Tarea 7 el escalado automático debe funcionar con los proxies.

## Opciones
| Criterio | **Linkerd** (elegida) | Istio |
|---|---|---|
| mTLS | Automático y siempre activo entre proxies | Configurable (PeerAuthentication STRICT) |
| Modo estricto | `default-inbound-policy: all-authenticated` en el namespace | `PeerAuthentication` STRICT |
| Autorización por identidad | `Server` + `AuthorizationPolicy` + `MeshTLSAuthentication` (ServiceAccount) | `AuthorizationPolicy` con `principals` |
| Consumo | Proxy en Rust, ~10-20 MB por pod; plano de control pequeño | Envoy ~50-100 MB por pod; istiod más pesado |
| Complejidad operativa | Baja (pocas CRD, CLI con `check`) | Alta (muchas CRD, más funciones de las necesarias) |
| Funciones de borde (gateway, WAF) | No incluye | Incluye gateway, pero sin WAF |

## Decisión
Se usa **Linkerd** (edge, proxies como *native sidecar*) con:
1. `linkerd.io/inject: enabled` y `config.linkerd.io/default-inbound-policy: all-authenticated` en el
   namespace `logiandes` → **mTLS estricto**: se rechaza cualquier conexión sin certificado de la malla.
2. Políticas por identidad (`k8s/base/60-politicas-malla.yaml`) que reflejan el C4: solo `gateway`
   invoca a `pedidos`; solo `pedidos` invoca a `facturacion:8081`; solo los 5 servicios llegan a
   RabbitMQ y PostgreSQL; un `Server` sin política = nadie entra.
3. El borde (Nginx + ModSecurity) es parte de la malla para sus conexiones **salientes**; su puerto de
   entrada 8443 se excluye del proxy para que Nginx vea la IP real (limitación de tasa por IP).

## Consecuencias
- (+) Cifrado y autenticación de todo el tráfico interno sin cambiar el código.
- (+) Menor consumo de memoria que Istio, clave en un solo equipo y para la Tarea 7.
- (−) El WAF y la validación de JWT no los da la malla: se resuelven en el borde y en el servicio (ADR 0008).
- (−) Riesgo residual: el tráfico Erlang entre nodos de RabbitMQ (4369, 25672) se excluye del proxy
  porque es el canal interno del clúster; se mitiga con la cookie de Erlang en un Secret y podría
  pasar a TLS de distribución de Erlang en producción.
