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
        }
    }
}
