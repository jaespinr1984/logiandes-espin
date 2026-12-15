# Modelo de amenazas STRIDE · LogiAndes (Tarea 6)

Base: diagrama de contenedores (vista ContenedoresT5) + borde e identidad de la Tarea 6
(`docs/diagramas/arquitectura-seguridad-t6.svg`).
Límites de confianza: (1) Internet → borde; (2) borde → malla `logiandes`; (3) entre servicios dentro
de la malla; (4) servicios → datos (RabbitMQ, PostgreSQL); (5) emisión de identidad (Keycloak).

Evidencia: `pruebas/resultados/seguridad-20261214-214234.log` (P0–P5, P7) y
`seguridad-20261214-214511.log` (P6), generados con `k8s/pruebas/seguridad.sh`.

| # | STRIDE | Amenaza (activo / límite) | Control implementado | Evidencia (Paso 4) | Riesgo residual |
|---|---|---|---|---|---|
| 1 | **S**poofing | Cliente sin identidad o con token falsificado (1) | JWT de Keycloak: firma RS256 vía JWKS, `iss`, `aud=api-pedidos`, `exp` (ADR 0008) | P4: sin token, firma alterada y token caducado → **401** (log: `motivo=token caducado (exp)`) | Robo de un token válido: vida de 5 min, sin *token binding* |
| 2 | **S**poofing | Pod o proceso que se hace pasar por un servicio interno (3) | mTLS estricto de Linkerd (`all-authenticated`); identidad = ServiceAccount | P6: pod sin malla → **403**; proxy: `client.tls=None(NoClientHello)` | Compromiso del plano de control o de la CA de Linkerd |
| 3 | **T**ampering | Inyección SQL / XSS (1) | ModSecurity + OWASP CRS 4.25 LTS en bloqueo, **PL2**, umbral 5 (ADR 0009); consultas parametrizadas | P1 SQLi → **403** (942100…, puntaje 40); P2 XSS → **403** (941100…) | 4 reglas excluidas solo en 2 campos de texto libre de `POST /api/pedidos` |
| 4 | **T**ampering | Alteración de mensajes entre servicios y broker (3, 4) | mTLS de la malla + AMQPS (TLS 1.3) a RabbitMQ; puertos 5671/5432 como *opaque* con mTLS | Todos los pods 2/2 con proxy; política `rabbitmq-amqps` | Tráfico Erlang entre nodos (4369, 25672) fuera del proxy (ADR 0007) |
| 5 | **R**epudiation | Un cliente niega una operación o un ataque (1) | Log del servicio con IP, `X-Request-ID`, motivo de 401/403; auditoría JSON de ModSecurity; log de proxies | Registros de P1, P2, P4, P5 y P7 en el log de pruebas | Logs en stdout de los pods, sin almacén central inmutable |
| 6 | **I**nformation disclosure | Lectura de tráfico o secretos (1, 3, repo) | TLS en el borde; mTLS interno; secretos generados en local (`.secretos/`, en `.gitignore`), cargados como Secrets; secretos de clientes rotados por API | `git ls-files` sin secretos; P6 | Secrets de Kubernetes sin cifrado KMS en el laboratorio |
| 7 | **I**nformation disclosure | Auditor con más permisos de los necesarios (1) | Rol por endpoint: auditor solo lee | P5: auditor GET **200**, POST **403**; cliente POST **201** | Autorización por rol, no por propietario del pedido |
| 8 | **D**enial of service | HTTP flood contra la API o el login (1) | `limit_req` por IP: API 10 r/s + ráfaga 20; auth 5 r/s + ráfaga 10 → **429** | P3: 200 r/s × 30 s → 5 459 × 429 y 320 × 200 (10/s); p95 4,24 s; luego GET 200 | Ataque distribuido desde muchas IP (requiere protección DDoS del proveedor) |
| 9 | **D**enial of service | Sobrecarga interna por un servicio comprometido (3) | Políticas por identidad limitan quién llama a quién; colas amortiguan picos (Tarea 5) | P7 | Un servicio legítimo comprometido aún puede llenar su propia cola |
| 10 | **E**levation of privilege | Servicio que invoca a otro no permitido por el C4 (3) | `Server` + `AuthorizationPolicy` + `MeshTLSAuthentication` por ServiceAccount | P7: notificaciones → facturación **403**; pedidos → facturación **200** | Políticas por puerto, no por ruta HTTP; la ruta exacta de la sonda (`/salud`) siempre se permite |
| 11 | **E**levation of privilege | Acceso a consolas de Keycloak o RabbitMQ (4, 5) | Keycloak solo vía borde (TLS, WAF, 5 r/s); API de RabbitMQ solo para `rabbitmq-init` | Política `rabbitmq-admin` | Consola de Keycloak en el mismo host `auth` (en producción: red de administración aparte) |
