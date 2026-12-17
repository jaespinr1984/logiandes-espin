-- Base de datos de LogiAndes para la Tarea 5.
-- Un esquema por servicio (simula "una base por servicio" dentro de un solo PostgreSQL).
-- Si ya tienes la base de la Tarea 3, puedes ejecutar este script sobre ella.

-- Tablas de mensajería que TODOS los servicios tienen:
--   outbox               -> mensajes por publicar (se escriben en la misma transacción que el negocio)
--   mensajes_procesados  -> message_id ya procesados (consumo idempotente)
--   duplicados_descartados -> evidencia de duplicados recibidos y descartados
CREATE OR REPLACE FUNCTION crear_tablas_mensajeria(esq text) RETURNS void AS $$
BEGIN
  EXECUTE format('CREATE SCHEMA IF NOT EXISTS %I', esq);
  EXECUTE format($f$
    CREATE TABLE IF NOT EXISTS %I.outbox (
      id           bigserial PRIMARY KEY,
      message_id   uuid        NOT NULL UNIQUE,
      exchange     text        NOT NULL,
      routing_key  text        NOT NULL,
      tipo         text        NOT NULL,
      cuerpo       jsonb       NOT NULL,
      creado_en    timestamptz NOT NULL DEFAULT now(),
      enviado_en   timestamptz NULL
    )$f$, esq);
  -- Proyecto final: contexto de traza (W3C traceparent) que el relevo copia a la cabecera del mensaje
  EXECUTE format('ALTER TABLE %I.outbox ADD COLUMN IF NOT EXISTS traza text NULL', esq);
  EXECUTE format('CREATE INDEX IF NOT EXISTS outbox_pendientes ON %I.outbox (id) WHERE enviado_en IS NULL', esq);
  EXECUTE format($f$
    CREATE TABLE IF NOT EXISTS %I.mensajes_procesados (
      message_id    uuid        PRIMARY KEY,
      tipo          text        NOT NULL,
      procesado_en  timestamptz NOT NULL DEFAULT now()
    )$f$, esq);
  EXECUTE format($f$
    CREATE TABLE IF NOT EXISTS %I.duplicados_descartados (
      id           bigserial PRIMARY KEY,
      message_id   uuid        NOT NULL,
      tipo         text        NOT NULL,
      recibido_en  timestamptz NOT NULL DEFAULT now()
    )$f$, esq);
END $$ LANGUAGE plpgsql;

SELECT crear_tablas_mensajeria(s)
FROM unnest(ARRAY['pedidos','orquestador','facturacion','rastreo','notificaciones']) AS s;

-- ===== Servicio de pedidos (productor) =====
CREATE TABLE IF NOT EXISTS pedidos.pedidos (
  pedido_id      uuid PRIMARY KEY,
  cliente        text          NOT NULL,
  origen         text          NOT NULL,
  destino        text          NOT NULL,
  peso_kg        numeric(10,2) NOT NULL,
  valor          numeric(12,2) NOT NULL,
  estado         text          NOT NULL,          -- PENDIENTE | CONFIRMADO | CANCELADO
  motivo         text          NULL,
  creado_en      timestamptz   NOT NULL DEFAULT now(),
  actualizado_en timestamptz   NOT NULL DEFAULT now()
);
-- Tarea 6: texto libre escrito por el cliente (provoca falsos positivos en el WAF)
ALTER TABLE pedidos.pedidos ADD COLUMN IF NOT EXISTS direccion_entrega text NULL;
ALTER TABLE pedidos.pedidos ADD COLUMN IF NOT EXISTS observaciones     text NULL;

-- ===== Orquestador de la SAGA (máquina de estados persistida) =====
CREATE TABLE IF NOT EXISTS orquestador.sagas (
  saga_id        uuid PRIMARY KEY,                -- = pedido_id
  estado         text        NOT NULL,
  datos          jsonb       NOT NULL,
  motivo         text        NULL,
  creada_en      timestamptz NOT NULL DEFAULT now(),
  actualizada_en timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS orquestador.saga_historial (
  id               bigserial PRIMARY KEY,
  saga_id          uuid        NOT NULL,
  estado_anterior  text        NOT NULL,
  estado_nuevo     text        NOT NULL,
  evento           text        NOT NULL,
  comando_enviado  text        NULL,
  en               timestamptz NOT NULL DEFAULT now()
);

-- ===== Facturación =====
-- OJO: a propósito NO hay UNIQUE(pedido_id). Así la prueba demuestra que la
-- idempotencia la garantiza el consumidor (mensajes_procesados) y no la tabla.
CREATE TABLE IF NOT EXISTS facturacion.facturas (
  factura_id     bigserial PRIMARY KEY,
  pedido_id      uuid          NOT NULL,
  valor          numeric(12,2) NOT NULL,
  estado         text          NOT NULL,          -- EMITIDA | ANULADA (compensación)
  creada_en      timestamptz   NOT NULL DEFAULT now(),
  actualizada_en timestamptz   NOT NULL DEFAULT now()
);

-- Tarea 7: sin este índice cada compensación (LiberarCredito) recorría toda la tabla. No es UNIQUE a propósito.
CREATE INDEX IF NOT EXISTS facturas_pedido ON facturacion.facturas (pedido_id);

-- ===== Rastreo (asignación de vehículos) =====
CREATE TABLE IF NOT EXISTS rastreo.asignaciones (
  id             bigserial PRIMARY KEY,
  pedido_id      uuid        NOT NULL,
  vehiculo       text        NOT NULL,
  estado         text        NOT NULL,            -- ASIGNADO | LIBERADO (compensación)
  creada_en      timestamptz NOT NULL DEFAULT now(),
  actualizada_en timestamptz NOT NULL DEFAULT now()
);

-- ===== Notificaciones =====
CREATE TABLE IF NOT EXISTS notificaciones.notificaciones (
  id          bigserial PRIMARY KEY,
  pedido_id   uuid        NOT NULL,
  tipo        text        NOT NULL,               -- PedidoConfirmado | PedidoCancelado
  mensaje     text        NOT NULL,
  enviada_en  timestamptz NOT NULL DEFAULT now()
);
