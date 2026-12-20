-- KIVORA fase 2: adjuntos, llamadas, notificaciones push y traducción

-- ============ ARCHIVOS ============
-- Un archivo pertenece a una conversación: solo sus miembros pueden descargarlo.
CREATE TABLE files (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id         uuid REFERENCES users(id) ON DELETE SET NULL,
  conversation_id  uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  storage_key      text NOT NULL UNIQUE,
  kind             text NOT NULL CHECK (kind IN ('image','video','audio','file')),
  mime             text NOT NULL,
  size_bytes       bigint NOT NULL CHECK (size_bytes > 0),
  original_name    text NOT NULL DEFAULT '',
  duration_ms      integer CHECK (duration_ms IS NULL OR duration_ms >= 0),
  width            integer,
  height           integer,
  created_at       timestamptz NOT NULL DEFAULT now(),
  deleted_at       timestamptz
);
CREATE INDEX files_conv_idx ON files(conversation_id);
CREATE INDEX files_owner_idx ON files(owner_id);

-- Cola de objetos a borrar del almacenamiento (se procesa en segundo plano, sobrevive a reinicios).
CREATE TABLE storage_deletions (
  storage_key  text PRIMARY KEY,
  queued_at    timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE messages DROP CONSTRAINT IF EXISTS messages_kind_check;
ALTER TABLE messages ADD CONSTRAINT messages_kind_check
  CHECK (kind IN ('text','system','image','video','audio','file','call'));
ALTER TABLE messages ADD COLUMN file_id uuid REFERENCES files(id) ON DELETE SET NULL;
ALTER TABLE messages ADD COLUMN meta jsonb;

-- ============ LLAMADAS ============
CREATE TABLE calls (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id  uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  caller_id        uuid REFERENCES users(id) ON DELETE SET NULL,
  callee_id        uuid REFERENCES users(id) ON DELETE SET NULL,
  media            text NOT NULL CHECK (media IN ('audio','video')),
  status           text NOT NULL DEFAULT 'ringing'
                   CHECK (status IN ('ringing','active','ended','missed','rejected','busy','failed')),
  created_at       timestamptz NOT NULL DEFAULT now(),
  answered_at      timestamptz,
  ended_at         timestamptz
);
CREATE INDEX calls_conv_idx ON calls(conversation_id, created_at DESC);

-- ============ PUSH ============
CREATE TABLE push_tokens (
  token       text PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  session_id  uuid REFERENCES sessions(id) ON DELETE CASCADE,
  platform    text NOT NULL CHECK (platform IN ('android','ios','web')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX push_tokens_user_idx ON push_tokens(user_id);

-- Preferencias del usuario (fase 2): idioma de traducción y notificaciones.
ALTER TABLE users ADD COLUMN preferred_language text NOT NULL DEFAULT 'es';
ALTER TABLE users ADD COLUMN notify_previews boolean NOT NULL DEFAULT false;

-- Si una fila de files desaparece (p. ej. por borrado en cascada de la conversación),
-- su objeto se encola para borrarlo del almacenamiento.
CREATE FUNCTION files_enqueue_deletion() RETURNS trigger AS $$
BEGIN
  INSERT INTO storage_deletions (storage_key) VALUES (OLD.storage_key) ON CONFLICT DO NOTHING;
  RETURN OLD;
END $$ LANGUAGE plpgsql;
CREATE TRIGGER files_after_delete AFTER DELETE ON files FOR EACH ROW EXECUTE FUNCTION files_enqueue_deletion();
