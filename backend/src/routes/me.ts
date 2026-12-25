import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { verifyPassword } from '../auth.js';
import { ApiError, notFound } from '../errors.js';
import { selfUser } from '../serializers.js';
import { LANGUAGES } from '../translate.js';

const patchSchema = z.object({
  displayName: z.string().trim().min(1).max(60).optional(),
  bio: z.string().max(280).optional(),
  avatarColor: z.string().regex(/^#[0-9A-Fa-f]{6}$/).optional(),
  isPublic: z.boolean().optional(),
  preferredLanguage: z.enum(LANGUAGES).optional(),
  notifyPreviews: z.boolean().optional(),
  phoneDiscoverable: z.boolean().optional(),
});

export async function meRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get('/', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query('SELECT * FROM users WHERE id=$1', [user.id]);
    if (!r.rows[0]) throw notFound('Usuario');
    return { user: selfUser(r.rows[0]) };
  });

  app.patch('/', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(patchSchema, req.body);
    const r = await db.query(
      `UPDATE users SET
         display_name = COALESCE($2, display_name),
         bio = COALESCE($3, bio),
         avatar_color = COALESCE($4, avatar_color),
         is_public = COALESCE($5, is_public),
         preferred_language = COALESCE($6, preferred_language),
         notify_previews = COALESCE($7, notify_previews),
         phone_discoverable = COALESCE($8, phone_discoverable),
         updated_at = now()
       WHERE id=$1 RETURNING *`,
      [user.id, b.displayName ?? null, b.bio ?? null, b.avatarColor ?? null, b.isPublic ?? null, b.preferredLanguage ?? null, b.notifyPreviews ?? null, b.phoneDiscoverable ?? null],
    );
    return { user: selfUser(r.rows[0]) };
  });

  // Token de notificaciones push de este dispositivo (FCM)
  app.put('/push-token', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ token: z.string().min(20).max(4096), platform: z.enum(['android', 'ios', 'web']).default('android') }), req.body);
    await db.query(
      `INSERT INTO push_tokens (token, user_id, session_id, platform) VALUES ($1,$2,$3,$4)
       ON CONFLICT (token) DO UPDATE SET user_id=EXCLUDED.user_id, session_id=EXCLUDED.session_id, updated_at=now()`,
      [b.token, user.id, user.sid, b.platform],
    );
    return { ok: true, pushEnabled: app.push.enabled };
  });

  app.delete('/push-token', async (req) => {
    const user = await app.requireAuth(req);
    await db.query('DELETE FROM push_tokens WHERE user_id=$1 AND session_id=$2', [user.id, user.sid]);
    return { ok: true };
  });

  // Dispositivos vinculados
  app.get('/sessions', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT id, device_name, created_at, last_used_at FROM sessions
       WHERE user_id=$1 AND revoked_at IS NULL AND expires_at > now() ORDER BY last_used_at DESC`,
      [user.id],
    );
    return {
      sessions: r.rows.map((s) => ({ id: s.id, deviceName: s.device_name, createdAt: s.created_at, lastUsedAt: s.last_used_at, current: s.id === user.sid })),
    };
  });

  app.delete<{ Params: { id: string } }>('/sessions/:id', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query('UPDATE sessions SET revoked_at=now() WHERE id=$1 AND user_id=$2 AND revoked_at IS NULL', [req.params.id, user.id]);
    if (r.rowCount === 0) throw notFound('Sesión');
    app.hub.disconnectSession(req.params.id);
    return { ok: true };
  });

  // Portabilidad (RGPD art. 20): exporta los datos del usuario
  app.get('/export', async (req) => {
    const user = await app.requireAuth(req);
    const [u, contacts, convs, msgs, follows, retro, files, calls] = await Promise.all([
      db.query('SELECT * FROM users WHERE id=$1', [user.id]),
      db.query('SELECT u.kivora_id, c.alias, c.created_at FROM contacts c JOIN users u ON u.id=c.contact_id WHERE c.owner_id=$1', [user.id]),
      db.query('SELECT c.id, c.kind, c.title, m.role, m.joined_at FROM conversation_members m JOIN conversations c ON c.id=m.conversation_id WHERE m.user_id=$1', [user.id]),
      db.query('SELECT id, conversation_id, body, created_at, edited_at, deleted_at FROM messages WHERE sender_id=$1 ORDER BY id', [user.id]),
      db.query('SELECT u.kivora_id, f.created_at FROM follows f JOIN users u ON u.id=f.followee_id WHERE f.follower_id=$1', [user.id]),
      db.query('SELECT nick, color, created_at FROM retro_profiles WHERE user_id=$1', [user.id]),
      db.query('SELECT id, conversation_id, kind, mime, size_bytes, original_name, created_at FROM files WHERE owner_id=$1 AND deleted_at IS NULL ORDER BY created_at', [user.id]),
      db.query('SELECT id, conversation_id, media, status, created_at, answered_at, ended_at, caller_id=$1 AS outgoing FROM calls WHERE caller_id=$1 OR callee_id=$1 ORDER BY created_at', [user.id]),
    ]);
    const me = u.rows[0];
    return {
      exportedAt: new Date().toISOString(),
      account: { ...selfUser(me), birthDate: me.birth_date, phoneVerifiedAt: me.phone_verified_at, ageVerificationMethod: me.age_verification_method },
      contacts: contacts.rows,
      conversations: convs.rows,
      messagesSent: msgs.rows,
      following: follows.rows,
      retroProfile: retro.rows[0] ?? null,
      // Los archivos se descargan uno a uno con GET /v1/files/:id
      filesUploaded: files.rows.map((f) => ({ ...f, url: `/v1/files/${f.id}` })),
      calls: calls.rows,
    };
  });

  // Derecho de supresión: borra la cuenta y sus datos en cascada
  app.delete('/', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ password: z.string().max(200) }), req.body);
    const r = await db.query('SELECT password_hash FROM users WHERE id=$1', [user.id]);
    if (!r.rows[0] || !(await verifyPassword(r.rows[0].password_hash, b.password))) {
      throw new ApiError(401, 'invalid_credentials', 'Contraseña incorrecta');
    }
    // Los archivos que subiste se borran del almacenamiento (el trigger encola su borrado físico)
    await db.query('DELETE FROM files WHERE owner_id=$1', [user.id]);
    await db.query('DELETE FROM users WHERE id=$1', [user.id]);
    app.hub.disconnectUser(user.id);
    return { ok: true };
  });
}
