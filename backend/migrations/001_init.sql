-- KIVORA fase 1: esquema inicial
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============ CUENTAS ============
CREATE TABLE users (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kivora_id        citext NOT NULL UNIQUE,          -- identificador público (@handle); nunca el teléfono
  email            citext NOT NULL UNIQUE,          -- solo para login, nunca visible a otros
  password_hash    text NOT NULL,
  display_name     text NOT NULL,
  bio              text NOT NULL DEFAULT '',
  avatar_color     text NOT NULL DEFAULT '#8B5CF6',
  birth_date       date NOT NULL,                   -- necesario para protección de menores; no se muestra
  is_public        boolean NOT NULL DEFAULT true,   -- perfil visible en WORLD
  is_admin         boolean NOT NULL DEFAULT false,
  age_verified_at  timestamptz,
  age_verification_method text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT kivora_id_format CHECK (kivora_id ~ '^[a-zA-Z0-9_.]{3,24}$')
);

-- Sesiones = dispositivos vinculados. El refresh token se guarda hasheado.
CREATE TABLE sessions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash    text NOT NULL UNIQUE,
  device_name   text NOT NULL DEFAULT 'Dispositivo',
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_used_at  timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  revoked_at    timestamptz
);
CREATE INDEX sessions_user_idx ON sessions(user_id);

CREATE TABLE age_verification_requests (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider    text NOT NULL,
  status      text NOT NULL CHECK (status IN ('pending','approved','rejected')),
  created_at  timestamptz NOT NULL DEFAULT now(),
  decided_at  timestamptz,
  decided_by  uuid REFERENCES users(id) ON DELETE SET NULL
);

-- ============ PRIVATE ============
CREATE TABLE contacts (
  owner_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  contact_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  alias       text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (owner_id, contact_id),
  CHECK (owner_id <> contact_id)
);

CREATE TABLE blocks (
  blocker_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id)
);

CREATE TABLE conversations (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind        text NOT NULL CHECK (kind IN ('direct','group')),
  title       text,
  description text NOT NULL DEFAULT '',
  direct_key  text UNIQUE,                     -- "uuidA:uuidB" ordenado, solo en chats directos
  created_by  uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  last_message_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE conversation_members (
  conversation_id uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role            text NOT NULL DEFAULT 'member' CHECK (role IN ('owner','admin','member')),
  joined_at       timestamptz NOT NULL DEFAULT now(),
  last_read_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (conversation_id, user_id)
);
CREATE INDEX conv_members_user_idx ON conversation_members(user_id);

CREATE TABLE messages (
  id               bigserial PRIMARY KEY,
  conversation_id  uuid NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id        uuid REFERENCES users(id) ON DELETE SET NULL,
  kind             text NOT NULL DEFAULT 'text' CHECK (kind IN ('text','system')),
  body             text NOT NULL,
  reply_to_id      bigint REFERENCES messages(id) ON DELETE SET NULL,
  created_at       timestamptz NOT NULL DEFAULT now(),
  edited_at        timestamptz,
  deleted_at       timestamptz
);
CREATE INDEX messages_conv_idx ON messages(conversation_id, id DESC);

-- ============ WORLD ============
CREATE TABLE follows (
  follower_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  followee_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (follower_id, followee_id),
  CHECK (follower_id <> followee_id)
);
CREATE INDEX follows_followee_idx ON follows(followee_id);

CREATE TABLE user_interests (
  user_id   uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  interest  text NOT NULL,
  PRIMARY KEY (user_id, interest)
);

-- ============ RETRO ============
-- El nick no se enlaza visiblemente con la cuenta. Solo el servidor conoce la relación.
CREATE TABLE retro_profiles (
  user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  nick        citext NOT NULL UNIQUE,
  anon_id     text NOT NULL UNIQUE,            -- HMAC del user_id; lo único que ven otros clientes
  color       text NOT NULL DEFAULT '#00E5FF',
  created_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT nick_format CHECK (nick ~ '^[a-zA-Z0-9_\-\[\]\^|]{2,16}$')
);

CREATE TABLE retro_rooms (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug          citext NOT NULL UNIQUE,
  name          text NOT NULL,
  description   text NOT NULL DEFAULT '',
  category      text NOT NULL DEFAULT 'general',
  language      text NOT NULL DEFAULT 'es',
  is_official   boolean NOT NULL DEFAULT false,
  is_private    boolean NOT NULL DEFAULT false,
  invite_code   text UNIQUE,
  password_hash text,
  capacity      integer NOT NULL DEFAULT 100 CHECK (capacity BETWEEN 2 AND 1000),
  rules         text NOT NULL DEFAULT '',
  created_by    uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz                    -- NULL = permanente
);

CREATE TABLE retro_room_mods (
  room_id  uuid NOT NULL REFERENCES retro_rooms(id) ON DELETE CASCADE,
  user_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (room_id, user_id)
);

CREATE TABLE retro_messages (
  id          bigserial PRIMARY KEY,
  room_id     uuid NOT NULL REFERENCES retro_rooms(id) ON DELETE CASCADE,
  user_id     uuid REFERENCES users(id) ON DELETE SET NULL,
  nick        text NOT NULL,
  color       text NOT NULL,
  body        text NOT NULL,
  reply_to_id bigint,
  kind        text NOT NULL DEFAULT 'text' CHECK (kind IN ('text','action','system')),
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX retro_messages_room_idx ON retro_messages(room_id, id DESC);
CREATE INDEX retro_messages_created_idx ON retro_messages(created_at);

CREATE TABLE retro_sanctions (
  id          bigserial PRIMARY KEY,
  room_id     uuid NOT NULL REFERENCES retro_rooms(id) ON DELETE CASCADE,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('kick','mute')),
  until       timestamptz NOT NULL,
  reason      text NOT NULL DEFAULT '',
  issued_by   uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX retro_sanctions_lookup ON retro_sanctions(room_id, user_id, until);

CREATE TABLE retro_blocks (
  blocker_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id)
);

-- ============ DENUNCIAS (transversal) ============
CREATE TABLE reports (
  id                bigserial PRIMARY KEY,
  reporter_id       uuid REFERENCES users(id) ON DELETE SET NULL,
  target_user_id    uuid REFERENCES users(id) ON DELETE SET NULL,
  context           text NOT NULL CHECK (context IN ('retro','private','world')),
  room_id           uuid,
  message_id        bigint,
  message_snapshot  text,                     -- copia del mensaje denunciado para revisión
  reason            text NOT NULL,
  details           text NOT NULL DEFAULT '',
  status            text NOT NULL DEFAULT 'open' CHECK (status IN ('open','reviewing','closed')),
  created_at        timestamptz NOT NULL DEFAULT now()
);
