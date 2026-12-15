# Pilar de seguridad (Well-Architected) · LogiAndes después de la Tarea 6

| Principio del pilar | Antes (Tareas 1–5) | Ahora (Tarea 6) | Pendiente |
|---|---|---|---|
| Base sólida de identidad | Usuarios por servicio en RabbitMQ | Keycloak (realm `logiandes`, BD persistente): roles, cliente público con PKCE, clientes confidenciales con *client credentials*; identidad de carga de trabajo = ServiceAccount + certificado de Linkerd | MFA para usuarios humanos; federación con el IdP corporativo |
| Seguridad en todas las capas | TLS solo hacia RabbitMQ | Borde (TLS + WAF + límite de tasa) → malla (mTLS + autorización por identidad) → servicio (JWT + rol) → datos (AMQPS, usuarios por servicio) | NetworkPolicies como segunda barrera bajo la malla |
| Mínimo privilegio | Permisos por cola | Solo `gateway` → `pedidos`; solo `pedidos` → `facturacion:8081`; auditor solo lee; pods sin token de K8s, sin root, raíz de solo lectura | Autorización por ruta HTTP y por propietario del pedido |
| Trazabilidad | Logs por servicio | `X-Request-ID` del borde; motivo de 401/403 en el log; auditoría JSON de ModSecurity; decisiones del proxy | Centralizar logs en un almacén inmutable con alertas |
| Proteger datos en tránsito y en reposo | TLS a RabbitMQ | TLS en el borde, mTLS en toda la malla; secretos fuera del repo | Cifrado de Secrets con KMS; TLS de distribución de Erlang |
| Automatizar la seguridad | — | Despliegue y pruebas de seguridad en scripts reproducibles (`k8s/scripts`, `k8s/pruebas/seguridad.sh`) | Ejecutar `seguridad.sh` en CI en cada cambio |
| Prepararse para incidentes | DLQ y reintentos | Límite de tasa probado con ráfaga; ciclo DetectionOnly → On documentado (ADR 0009) | *Runbook* de incidente y rotación de certificados de la malla |
