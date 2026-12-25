-- Número de teléfono verificado (registro como en las apps de mensajería) y descubrimiento de contactos.
ALTER TABLE users ADD COLUMN phone_e164 text UNIQUE CHECK (phone_e164 IS NULL OR phone_e164 ~ '^\+[1-9][0-9]{6,14}$');
ALTER TABLE users ADD COLUMN phone_verified_at timestamptz;
ALTER TABLE users ADD COLUMN phone_discoverable boolean NOT NULL DEFAULT true;

-- Retos de verificación inversa: el usuario envía "KIVORA <código>" por WhatsApp al número de KIVORA.
CREATE TABLE phone_challenges (
  code        text PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL,
  consumed_at timestamptz
);
CREATE INDEX phone_challenges_user_idx ON phone_challenges(user_id);
