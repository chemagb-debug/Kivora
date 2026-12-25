import type { FastifyInstance } from 'fastify';
import { createHmac, randomInt, timingSafeEqual } from 'node:crypto';
import { parse, z } from '../validate.js';
import { ApiError } from '../errors.js';
import { publicUser } from '../serializers.js';

const E164 = /^\+[1-9][0-9]{6,14}$/;

/**
 * Verificación del número de teléfono SIN coste de SMS ("verificación inversa"):
 * la app abre WhatsApp con "KIVORA <código>" dirigido al número de KIVORA; el usuario lo envía
 * y el webhook de WhatsApp Cloud API nos entrega el mensaje junto con el número real del remitente.
 * Recibir mensajes de usuarios no tiene coste en la plataforma de WhatsApp Business.
 */
export async function phoneRoutes(app: FastifyInstance) {
  const { db, cfg, hub } = app;
  const p = cfg.phone;

  async function markVerified(userId: string, phone: string) {
    // Un número pertenece a una sola cuenta: la última que lo verifica (como en las apps de mensajería).
    await db.query('UPDATE users SET phone_e164=NULL, phone_verified_at=NULL WHERE phone_e164=$1 AND id<>$2', [phone, userId]);
    await db.query('UPDATE users SET phone_e164=$2, phone_verified_at=now(), updated_at=now() WHERE id=$1', [userId, phone]);
    hub.sendToUser(userId, { type: 'phone.verified', phone });
  }

  /** Procesa el texto recibido de un número; devuelve true si verificó una cuenta. */
  async function consume(fromPhone: string, text: string) {
    const m = /KIVORA\s*[-:]?\s*(\d{6})/i.exec(text);
    if (!m || !E164.test(fromPhone)) return false;
    const r = await db.query(
      `UPDATE phone_challenges SET consumed_at=now() WHERE code=$1 AND consumed_at IS NULL AND expires_at > now() RETURNING user_id`,
      [m[1]],
    );
    if (!r.rowCount) return false;
    await markVerified(r.rows[0].user_id, fromPhone);
    return true;
  }

  app.get('/phone/status', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query('SELECT phone_e164, phone_verified_at FROM users WHERE id=$1', [user.id]);
    return { provider: p.provider, required: p.required, verified: !!r.rows[0]?.phone_verified_at, phone: r.rows[0]?.phone_e164 ?? null };
  });

  app.post('/phone/challenge', { config: { rateLimit: { max: 10, timeWindow: '10 minutes' } } }, async (req) => {
    const user = await app.requireAuth(req);
    if (p.provider === 'none') throw new ApiError(501, 'phone_verification_disabled', 'La verificación de teléfono no está activada en este servidor');
    await db.query('DELETE FROM phone_challenges WHERE user_id=$1 OR expires_at < now()', [user.id]);
    let code = '';
    for (let i = 0; i < 5; i++) {
      code = String(randomInt(0, 1_000_000)).padStart(6, '0');
      const ins = await db.query(
        `INSERT INTO phone_challenges (code, user_id, expires_at) VALUES ($1,$2, now() + make_interval(mins => $3))
         ON CONFLICT (code) DO NOTHING`,
        [code, user.id, p.challengeTtlMin],
      );
      if (ins.rowCount) break;
      code = '';
    }
    if (!code) throw new ApiError(503, 'busy', 'Inténtalo de nuevo');
    const text = `KIVORA ${code}`;
    return {
      provider: p.provider,
      code,
      text,
      whatsappUrl: p.provider === 'whatsapp' ? `https://wa.me/${p.whatsappNumber}?text=${encodeURIComponent(text)}` : null,
      expiresInSec: p.challengeTtlMin * 60,
    };
  });

  // SOLO PRUEBAS: verifica sin WhatsApp. El servidor se niega a arrancar con "dev" en producción.
  app.post('/phone/dev-verify', async (req) => {
    const user = await app.requireAuth(req);
    if (p.provider !== 'dev') throw new ApiError(404, 'not_found', 'No disponible');
    const b = parse(z.object({ phone: z.string().regex(E164, 'Número en formato internacional, p. ej. +34600111222') }), req.body);
    await markVerified(user.id, b.phone);
    return { ok: true, phone: b.phone };
  });

  // ----- Webhook de WhatsApp Cloud API -----
  app.get('/webhooks/whatsapp', async (req, reply) => {
    const q = req.query as Record<string, string>;
    if (p.provider === 'whatsapp' && q['hub.mode'] === 'subscribe' && q['hub.verify_token'] === p.whatsappVerifyToken) {
      return reply.type('text/plain').send(q['hub.challenge'] ?? '');
    }
    return reply.status(403).send();
  });

  app.register(async (scope) => {
    // Se necesita el cuerpo exacto para comprobar la firma X-Hub-Signature-256.
    scope.addContentTypeParser('application/json', { parseAs: 'buffer' }, (_req, body, done) => done(null, body));
    scope.post('/webhooks/whatsapp', { config: { rateLimit: { max: 600, timeWindow: '1 minute' } } }, async (req, reply) => {
      if (p.provider !== 'whatsapp') return reply.status(404).send();
      const raw = req.body as Buffer;
      const sig = String(req.headers['x-hub-signature-256'] ?? '');
      const expected = 'sha256=' + createHmac('sha256', p.whatsappAppSecret).update(raw).digest('hex');
      if (sig.length !== expected.length || !timingSafeEqual(Buffer.from(sig), Buffer.from(expected))) {
        return reply.status(401).send();
      }
      let payload: any;
      try { payload = JSON.parse(raw.toString('utf8')); } catch { return reply.status(400).send(); }
      for (const entry of payload?.entry ?? []) {
        for (const change of entry?.changes ?? []) {
          for (const msg of change?.value?.messages ?? []) {
            if (msg?.type === 'text' && typeof msg.from === 'string') {
              // No se guarda el contenido: solo se busca el código de verificación.
              await consume('+' + msg.from.replace(/[^0-9]/g, ''), String(msg.text?.body ?? '')).catch((e) => req.log.warn({ err: e }, 'webhook whatsapp'));
            }
          }
        }
      }
      return reply.status(200).send('ok');
    });
  });

  // ----- Descubrimiento de contactos de la agenda -----
  // Los números se usan solo para comparar en memoria y no se guardan ni se registran en logs.
  app.post('/contacts/discover', { config: { rateLimit: { max: 10, timeWindow: '10 minutes' } }, logLevel: 'warn' }, async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ phones: z.array(z.string().regex(E164)).max(3000) }), req.body);
    const phones = [...new Set(b.phones)];
    if (!phones.length) return { matches: [] };
    const r = await db.query(
      `SELECT u.*, EXISTS(SELECT 1 FROM contacts c WHERE c.owner_id=$1 AND c.contact_id=u.id) AS is_contact
       FROM users u
       WHERE u.phone_e164 = ANY($2::text[]) AND u.phone_verified_at IS NOT NULL AND u.phone_discoverable AND u.id <> $1
       AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id=u.id AND b.blocked_id=$1) OR (b.blocker_id=$1 AND b.blocked_id=u.id))`,
      [user.id, phones],
    );
    return { matches: r.rows.map((u) => ({ phone: u.phone_e164, isContact: u.is_contact, user: publicUser(u) })) };
  });

  if (p.provider === 'none') app.log.info('Verificación de teléfono desactivada (PHONE_VERIFICATION_PROVIDER=none)');
}
