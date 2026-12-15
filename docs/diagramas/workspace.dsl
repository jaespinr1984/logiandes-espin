/*
 * LogiAndes · Diagramas C4 como código (Structurizr DSL)
 * Ver en: Structurizr Lite (docker run -it --rm -p 8080:8080 -v $PWD:/usr/local/structurizr structurizr/lite)
 * o pegar en https://structurizr.com/dsl
 */
workspace "LogiAndes" "Arquitectura inicial de la plataforma logística LogiAndes" {

    model {
        cliente   = person "Cliente corporativo" "Crea pedidos y consulta su estado."
        conductor = person "Conductor" "Reporta ubicación y confirma entregas."
        operador  = person "Operador de despacho" "Asigna pedidos a rutas y conductores."

        sri     = softwareSystem "SRI - Facturación electrónica" "Autoriza comprobantes electrónicos." "Externo"
        pagos   = softwareSystem "Pasarela de pagos" "Procesa cobros con tarjeta y transferencia." "Externo"
        mapas   = softwareSystem "Proveedor de mapas y geocodificación" "Calcula rutas y geocodifica direcciones." "Externo"

        logiandes = softwareSystem "Plataforma logística LogiAndes" "Gestiona pedidos, despacho, rastreo, facturación y cobros." {
            app_movil = container "App del conductor" "Envía posiciones y pruebas de entrega; buffer sin señal." "Flutter (móvil)" "Movil"
            portal    = container "Portal web" "Interfaz de clientes y operadores." "SPA React" "Web"
            lb        = container "Balanceador" "Termina TLS y reparte carga; retira nodos con health checks." "AWS ALB (HAProxy en dev)" "Redundante"
            api       = container "Aplicación LogiAndes" "Monolito modular: pedidos, despacho, rastreo, facturación, pagos, clientes." "Java 21 / Spring Boot en EC2, 2 AZ" "Redundante"
            worker    = container "Worker de integraciones" "Procesa el outbox y envía comprobantes al SRI con reintentos." "Spring Boot, perfil worker (en los mismos nodos)" "Redundante"
            bd_tx     = container "BD transaccional" "Pedidos, clientes, facturación, outbox." "Amazon RDS PostgreSQL 16 Multi-AZ" "BaseDatos,SPOF"
            bd_rastreo= container "BD de rastreo" "Historial de posiciones (tabla particionada)." "PostgreSQL (misma instancia RDS en MVP)" "BaseDatos,SPOF"
            docs      = container "Almacén de documentos" "Comprobantes XML/PDF y fotos de entrega." "Amazon S3 versionado + replicación" "BaseDatos"
            secretos  = container "Secretos" "Certificado de firma SRI, llaves de pasarela, credenciales." "AWS Secrets Manager"
            obs       = container "Observabilidad" "Métricas, logs y alarmas sobre SLO." "Amazon CloudWatch"
            bastion   = container "Bastión" "Único acceso administrativo." "EC2 t3.micro (SSH 22 solo IP admin)" "SPOF"
            # --- Tarea 5: integración asíncrona (RabbitMQ + outbox + SAGA) ---
            svc_pedidos = container "Servicio de pedidos" "API de pedidos; productor con outbox transaccional (T1, T4, C1)." "Python / Flask" "T5"
            orquestador = container "Orquestador SAGA" "Máquina de estados persistida del flujo de pedido; envía comandos y compensaciones." "Python" "T5"
            facturacion = container "Facturación" "Consumidor idempotente: reserva y libera cupo de crédito (T2/C2)." "Python" "T5"
            rastreo     = container "Rastreo" "Consumidor idempotente: asigna y libera vehículos (T3/C3)." "Python" "T5"
            notif       = container "Notificaciones" "Consumidor idempotente: avisa al cliente el resultado." "Python" "T5"
            broker      = container "Clúster RabbitMQ" "3 nodos, colas de quórum, TLS, reintentos con TTL y DLQ por dominio." "RabbitMQ 4.1" "Cola,T5,Redundante"
            prom        = container "Prometheus" "Métricas por cola y alertas MensajesEnDLQ y ColaAcumulada." "Prometheus 3" "T5"
        }

        # Contexto
        cliente   -> logiandes "Crea pedidos, consulta estado" "HTTPS"
        conductor -> logiandes "Reporta ubicación y entregas" "HTTPS (MQTT futuro)"
        operador  -> logiandes "Asigna rutas" "HTTPS"
        logiandes -> sri   "Emite comprobantes" "HTTPS/SOAP"
        logiandes -> pagos "Cobra" "HTTPS/REST"
        logiandes -> mapas "Calcula rutas" "HTTPS/REST"

        # Contenedores
        cliente   -> portal "Usa" "HTTPS"
        operador  -> portal "Usa" "HTTPS"
        conductor -> app_movil "Usa"
        portal    -> lb "Llama a la API" "HTTPS 443"
        app_movil -> lb "Envía posiciones y entregas" "HTTPS 443"
        lb        -> api "Reenvía solicitudes, health check /healthz" "HTTP 8080"
        api       -> bd_tx "Lee y escribe" "SQL/TLS 5432"
        api       -> bd_rastreo "Escribe posiciones" "SQL/TLS 5432"
        api       -> docs "Guarda documentos" "HTTPS"
        api       -> pagos "Cobra" "HTTPS/REST"
        api       -> mapas "Calcula rutas" "HTTPS/REST"
        api       -> secretos "Lee secretos" "HTTPS"
        api       -> obs "Envía métricas y logs" "HTTPS"
        worker    -> bd_tx "Lee outbox (SKIP LOCKED)" "SQL/TLS 5432"
        worker    -> sri "Envía comprobantes con reintentos" "HTTPS/SOAP"
        worker    -> docs "Guarda XML autorizado" "HTTPS"
        bastion   -> api "Administración (ProxyJump)" "SSH 22"
        # Tarea 5: integración asíncrona
        portal      -> svc_pedidos "Crea pedidos" "HTTPS/JSON"
        svc_pedidos -> bd_tx "Pedido + outbox en una transacción" "SQL 5432"
        orquestador -> bd_tx "Estado de la SAGA + outbox" "SQL 5432"
        facturacion -> bd_tx "Facturas + mensajes_procesados" "SQL 5432"
        rastreo     -> bd_tx "Asignaciones + mensajes_procesados" "SQL 5432"
        notif       -> bd_tx "Notificaciones + mensajes_procesados" "SQL 5432"
        svc_pedidos -> broker "Publica eventos con confirmación; consume comandos" "AMQPS 5671"
        orquestador -> broker "Consume eventos; publica comandos" "AMQPS 5671"
        facturacion -> broker "Consume comandos; publica eventos" "AMQPS 5671"
        rastreo     -> broker "Consume comandos; publica eventos" "AMQPS 5671"
        notif       -> broker "Consume PedidoConfirmado/PedidoCancelado" "AMQPS 5671"
        prom        -> broker "Lee métricas de colas" "HTTP 15692"
    }

    views {
        systemContext logiandes "Contexto" "C4 nivel 1 - Contexto de LogiAndes" {
            include *
            autoLayout tb
        }
        container logiandes "Contenedores" "C4 nivel 2 - Contenedores de LogiAndes" {
            include *
            autoLayout tb
        }
        container logiandes "ContenedoresT5" "C4 nivel 2 - Integración asíncrona (Tarea 5)" {
            include cliente operador portal svc_pedidos orquestador facturacion rastreo notif broker prom bd_tx
            autoLayout lr
        }
        styles {
            element "Person"         { shape Person background #08427b color #ffffff }
            element "Software System"{ background #1168bd color #ffffff }
            element "Externo"        { background #999999 color #ffffff }
            element "Container"      { background #438dd5 color #ffffff }
            element "BaseDatos"      { shape Cylinder }
            element "Web"            { shape WebBrowser }
            element "Movil"          { shape MobileDevicePortrait }
            element "Redundante"     { stroke #2e7d32 strokeWidth 6 }
            element "SPOF"           { stroke #c62828 strokeWidth 6 }
            element "Cola"           { shape Pipe }
            element "T5"             { background #6a1b9a color #ffffff }
        }
    }
}
