workspace "LogiAndes" "Arquitectura inicial de LogiAndes" {

    !identifiers hierarchical

    model {
        cliente = person "Cliente" "Crea pedidos y consulta entregas."
        operador = person "Operador" "Administra pedidos, asignaciones e incidencias."
        conductor = person "Conductor" "Registra ubicación y confirma entregas."

        pagos = softwareSystem "Pasarela de pagos" "Autoriza y confirma pagos." "Externo"
        mapas = softwareSystem "Mapas y rutas" "Proporciona geocodificación y rutas." "Externo"
        notificaciones = softwareSystem "Correo y SMS" "Envía notificaciones." "Externo"
        erp = softwareSystem "ERP / Contabilidad" "Recibe facturas y asientos." "Externo"

        logiandes = softwareSystem "LogiAndes" "Gestiona pedidos, rastreo y facturación." {
            edge = container "CloudFront + WAF" "Distribuye el portal y protege el acceso." "Amazon CloudFront / AWS WAF" "Redundante"
            portal = container "Portal web" "Interfaz de clientes y operadores." "React / Amazon S3"
            alb = container "Balanceador" "Distribuye solicitudes entre tareas saludables." "Application Load Balancer" "Redundante"
            api = container "API / Monolito modular" "Pedidos, rastreo, facturación e integraciones." "Amazon ECS Fargate" "Redundante"
            workers = container "Workers" "Procesan operaciones asíncronas y reintentos." "Amazon ECS Fargate" "Redundante"
            queue = container "Mensajería" "Colas, eventos, reintentos y mensajes no procesables." "Amazon SQS / EventBridge"
            db = container "Base transaccional" "Pedidos, facturas, usuarios y entregas." "Amazon RDS PostgreSQL Multi-AZ" "Redundante"
            tracking = container "Datos de rastreo" "Eventos de ubicación y último estado." "Amazon DynamoDB" "Datos"
            documents = container "Documentos" "Facturas, comprobantes y evidencias." "Amazon S3" "Datos"
            cache = container "Caché" "Datos temporales y consultas frecuentes." "Amazon ElastiCache Redis Multi-AZ" "Redundante"
            observability = container "Observabilidad" "Métricas, logs, alarmas y auditoría." "Amazon CloudWatch / CloudTrail"
        }

        cliente -> logiandes.edge "Usa el portal y consulta pedidos" "HTTPS"
        operador -> logiandes.edge "Administra la operación" "HTTPS"
        conductor -> logiandes.alb "Reporta ubicación y entrega" "HTTPS/JSON"

        logiandes.edge -> logiandes.portal "Entrega la aplicación web" "HTTPS"
        logiandes.portal -> logiandes.alb "Invoca operaciones" "HTTPS/JSON"
        logiandes.alb -> logiandes.api "Enruta solicitudes" "HTTP interno"

        logiandes.api -> logiandes.db "Lee y escribe transacciones" "TLS/SQL"
        logiandes.api -> logiandes.tracking "Registra y consulta rastreo" "HTTPS/AWS API"
        logiandes.api -> logiandes.documents "Almacena documentos" "HTTPS/AWS API"
        logiandes.api -> logiandes.cache "Consulta datos temporales" "TLS/RESP"
        logiandes.api -> logiandes.queue "Publica eventos" "HTTPS/AWS API"

        logiandes.workers -> logiandes.queue "Consume mensajes" "SQS long polling"
        logiandes.api -> pagos "Autoriza pagos" "HTTPS/REST"
        logiandes.api -> mapas "Consulta rutas" "HTTPS/REST"
        logiandes.workers -> notificaciones "Envía avisos" "HTTPS/REST"
        logiandes.workers -> erp "Publica facturas" "HTTPS/REST"

        logiandes.api -> logiandes.observability "Envía métricas, logs y trazas" "HTTPS"
        logiandes.workers -> logiandes.observability "Envía métricas y logs" "HTTPS"
        logiandes.edge -> logiandes.observability "Registra accesos y eventos" "HTTPS"
    }

    views {
        systemContext logiandes "Contexto" {
            title "LogiAndes - Diagrama de contexto"
            include *
            autoLayout lr
        }

        container logiandes "Contenedores" {
            title "LogiAndes - Diagrama de contenedores"
            include *
            autoLayout lr
        }

        styles {
            element "Person" {
                shape Person
                background #D9EAF7
                color #17365D
            }

            element "Software System" {
                background #9CC2E5
                color #17365D
            }

            element "Container" {
                shape RoundedBox
                background #D9EAF7
                color #17365D
            }

            element "Externo" {
                background #FFF2CC
                color #7F6000
                border #BF9000
            }

            element "Redundante" {
                border #548235
                strokeWidth 4
            }

            element "Datos" {
                shape Cylinder
            }

            relationship "Relationship" {
                color #666666
                thickness 2
                routing Orthogonal
            }
        }

        themes default
    }

    configuration {
        scope softwaresystem
    }
}
