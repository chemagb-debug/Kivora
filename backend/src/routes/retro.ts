import type { FastifyInstance } from 'fastify';
import { randomBytes } from 'node:crypto';
import { parse, z } from '../validate.js';
import { ageFromBirthDate, anonId, hashPassword } from '../auth.js';
import { badRequest, conflict, forbidden, notFound } from '../errors.js';
import {
  NICK_COLORS, RETRO_CATEGORIES, RETRO_LANGUAGES, isRoomMod, recentRetroMessages, requireRetroIdentity,
} from '../retro.js';

const MAX_ROOMS_PER_USER = 5;

export async function retroRoutes(app: FastifyInstance) {
  const { db, cfg, hub } = app;

  function serializeRoom(r: any, opts: { isMod?: boolean; isOwner?: boolean } = {}) {
    return {
      id: r.id,
      slug: r.slug,
      name: r.name,
      description: r.description,
      category: r.category,
      language: r.language,
      isOfficial: r.is_official,
      isPrivate: r.is_private,
      hasPassword: !!r.password_hash,
      capacity: r.capacity,
      rules: r.rules,
      online: hub.retroOnlineCount(r.id),
      expiresAt: r.expires_at,
      createdAt: r.created_at,
      isMod: !!opts.isMod,
      isOwner: !!opts.isOwner,
      // El código de invitación solo lo ven el creador y los moderadores
      inviteCode: opts.isMod ? r.invite_code : undefined,
    };
  }

  app.get('/meta', async () => ({ categories: RETRO_CATEGORIES, languages: RETRO_LANGUAGES, colors: NICK_COLORS }));

  app.get('/me', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT u.birth_date, u.age_verified_at, p.nick, p.color, p.anon_id
       FROM users u LEFT JOIN retro_profiles p ON p.user_id=u.id WHERE u.id=$1`,
      [user.id],
    );
    const u = r.rows[0];
    const declaredAdult = ageFromBirthDate(u.birth_date) >= 18;
    return {
      declaredAdult,
      ageVerified: !!u.age_verified_at,
      eligible: declaredAdult && !!u.age_verified_at,
      ageVerificationProvider: cfg.ageVerificationProvider,
      profile: u.nick ? { nick: u.nick, color: u.color, uid: u.anon_id } : null,
    };
  });

  app.put('/me', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({
      nick: z.string().regex(/^[a-zA-Z0-9_\-\[\]\^|]{2,16}$/, '2-16 caracteres: letras, números y _-[]^|'),
      color: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
    }), req.body);
    const u = (await db.query('SELECT birth_date, age_verified_at FROM users WHERE id=$1', [user.id])).rows[0];
    if (ageFromBirthDate(u.birth_date) < 18) throw forbidden('KIVORA RETRO es solo para mayores de 18 años');
    if (!u.age_verified_at) throw Object.assign(forbidden('Necesitas verificar tu mayoría de edad'), { code: 'age_verification_required' });
    const taken = await db.query('SELECT user_id FROM retro_profiles WHERE nick=$1', [b.nick]);
    if (taken.rows[0] && taken.rows[0].user_id !== user.id) throw conflict('Ese nick ya está en uso', 'nick_taken');
    const r = await db.query(
      `INSERT INTO retro_profiles (user_id, nick, color, anon_id) VALUES ($1,$2,$3,$4)
       ON CONFLICT (user_id) DO UPDATE SET nick=EXCLUDED.nick, color=EXCLUDED.color RETURNING *`,
      [user.id, b.nick, b.color, anonId(cfg, user.id)],
    );
    return { profile: { nick: r.rows[0].nick, color: r.rows[0].color, uid: r.rows[0].anon_id } };
  });

  app.get('/rooms', async (req) => {
    const user = await app.requireAuth(req);
    const q = parse(z.object({
      q: z.string().trim().max(60).optional(),
      category: z.enum(RETRO_CATEGORIES).optional(),
      language: z.enum(RETRO_LANGUAGES).optional(),
      mine: z.enum(['true', 'false']).optional(),
    }), req.query);
    const term = q.q ? q.q.replace(/[%_\\]/g, (c) => '\\' + c) : null;
    const r = await db.query(
      `SELECT r.*, (r.created_by = $1) AS is_owner,
         (r.created_by = $1 OR EXISTS (SELECT 1 FROM retro_room_mods m WHERE m.room_id=r.id AND m.user_id=$1)) AS is_mod
       FROM retro_rooms r
       WHERE (r.expires_at IS NULL OR r.expires_at > now())
         AND ($5::boolean IS TRUE AND (r.created_by=$1 OR EXISTS (SELECT 1 FROM retro_room_mods m WHERE m.room_id=r.id AND m.user_id=$1))
              OR $5::boolean IS NOT TRUE AND NOT r.is_private)
         AND ($2::text IS NULL OR r.name ILIKE '%' || $2 || '%' OR r.description ILIKE '%' || $2 || '%')
         AND ($3::text IS NULL OR r.category = $3)
         AND ($4::text IS NULL OR r.language = $4)
       ORDER BY r.is_official DESC, r.created_at`,
      [user.id, term, q.category ?? null, q.language ?? null, q.mine === 'true'],
    );
    const rooms = r.rows.map((x) => serializeRoom(x, { isMod: x.is_mod, isOwner: x.is_owner }));
    // Salas oficiales primero; dentro de cada grupo, las más animadas arriba.
    rooms.sort((a, b) => Number(b.isOfficial) - Number(a.isOfficial) || b.online - a.online);
    return { rooms };
  });

  app.post('/rooms', { config: { rateLimit: { max: 10, timeWindow: '1 hour' } } }, async (req, reply) => {
    const user = await app.requireAuth(req);
    await requireRetroIdentity(db, cfg, user.id);
    const b = parse(z.object({
      name: z.string().trim().min(3).max(40),
      description: z.string().trim().max(200).default(''),
      category: z.enum(RETRO_CATEGORIES).default('general'),
      language: z.enum(RETRO_LANGUAGES).default('es'),
      isPrivate: z.boolean().default(false),
      password: z.string().min(4).max(64).optional(),
      capacity: z.number().int().min(2).max(500).default(50),
      rules: z.string().trim().max(1000).default(''),
      durationHours: z.number().int().min(1).max(24 * 30).nullable().default(null),
    }), req.body);
    const owned = await db.query(
      'SELECT count(*)::int AS n FROM retro_rooms WHERE created_by=$1 AND (expires_at IS NULL OR expires_at > now())',
      [user.id],
    );
    if (owned.rows[0].n >= MAX_ROOMS_PER_USER) throw badRequest(`Puedes tener como máximo ${MAX_ROOMS_PER_USER} salas activas`);
    const base = b.name.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 30) || 'sala';
    const slug = `${base}-${randomBytes(3).toString('hex')}`;
    const r = await db.query(
      `INSERT INTO retro_rooms (slug, name, description, category, language, is_private, invite_code, password_hash, capacity, rules, created_by, expires_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11, CASE WHEN $12::int IS NULL THEN NULL ELSE now() + ($12::int * interval '1 hour') END)
       RETURNING *`,
      [slug, b.name, b.description, b.category, b.language, b.isPrivate, randomBytes(6).toString('base64url'),
        b.password ? await hashPassword(b.password) : null, b.capacity, b.rules, user.id, b.durationHours],
    );
    reply.status(201);
    return { room: serializeRoom(r.rows[0], { isMod: true, isOwner: true }) };
  });

  app.get('/rooms/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    const r = await db.query('SELECT * FROM retro_rooms WHERE id=$1 AND (expires_at IS NULL OR expires_at > now())', [id]);
    const room = r.rows[0];
    if (!room) throw notFound('Sala');
    const mod = await isRoomMod(db, id, user.id);
    if (room.is_private && !mod) throw notFound('Sala');
    return { room: serializeRoom(room, { isMod: mod, isOwner: room.created_by === user.id }) };
  });

  app.post('/rooms/join-by-invite', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ code: z.string().trim().min(4).max(40) }), req.body);
    const r = await db.query('SELECT * FROM retro_rooms WHERE invite_code=$1 AND (expires_at IS NULL OR expires_at > now())', [b.code]);
    if (!r.rows[0]) throw notFound('Invitación');
    const mod = await isRoomMod(db, r.rows[0].id, user.id);
    return { room: serializeRoom(r.rows[0], { isMod: mod, isOwner: r.rows[0].created_by === user.id }) };
  });

  app.delete('/rooms/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    const r = await db.query('SELECT created_by, is_official FROM retro_rooms WHERE id=$1', [id]);
    if (!r.rows[0]) throw notFound('Sala');
    const isAdmin = (await db.query('SELECT is_admin FROM users WHERE id=$1', [user.id])).rows[0]?.is_admin;
    if (r.rows[0].created_by !== user.id && !isAdmin) throw forbidden('Solo el creador puede cerrar la sala');
    hub.closeRetroRoom(id, 'La sala ha sido cerrada');
    await db.query('DELETE FROM retro_rooms WHERE id=$1', [id]);
    return { ok: true };
  });

  app.get('/rooms/:id/messages', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    await requireRetroIdentity(db, cfg, user.id);
    if (!hub.isInRetroRoom(user.id, id)) throw forbidden('Entra en la sala para leer sus mensajes');
    return { messages: await recentRetroMessages(db, id, 100) };
  });

  // Denuncias: se guarda una copia del mensaje para revisión humana.
  app.post('/reports', { config: { rateLimit: { max: 20, timeWindow: '1 hour' } } }, async (req, reply) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({
      roomId: z.uuid(),
      messageId: z.string().regex(/^\d+$/).optional(),
      uid: z.string().max(20).optional(),
      reason: z.enum(['acoso', 'amenazas', 'spam', 'estafa', 'menor', 'contenido_ilegal', 'datos_personales', 'otro']),
      details: z.string().max(1000).default(''),
    }), req.body);
    let targetUserId: string | null = null;
    let snapshot: string | null = null;
    if (b.messageId) {
      const m = await db.query('SELECT user_id, nick, body FROM retro_messages WHERE id=$1 AND room_id=$2', [b.messageId, b.roomId]);
      if (!m.rows[0]) throw notFound('Mensaje');
      targetUserId = m.rows[0].user_id;
      snapshot = `<${m.rows[0].nick}> ${m.rows[0].body}`;
    } else if (b.uid) {
      const p = await db.query('SELECT user_id FROM retro_profiles WHERE anon_id=$1', [b.uid]);
      targetUserId = p.rows[0]?.user_id ?? null;
    }
    if (!targetUserId && !b.messageId) throw badRequest('Indica el mensaje o el usuario denunciado');
    await db.query(
      `INSERT INTO reports (reporter_id, target_user_id, context, room_id, message_id, message_snapshot, reason, details)
       VALUES ($1,$2,'retro',$3,$4,$5,$6,$7)`,
      [user.id, targetUserId, b.roomId, b.messageId ?? null, snapshot, b.reason, b.details],
    );
    reply.status(201);
    return { ok: true };
  });

  app.get('/blocks', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT p.anon_id, p.nick FROM retro_blocks b JOIN retro_profiles p ON p.user_id=b.blocked_id WHERE b.blocker_id=$1`,
      [user.id],
    );
    return { blocked: r.rows.map((x) => ({ uid: x.anon_id, nick: x.nick })) };
  });

  app.post('/blocks', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ uid: z.string().min(4).max(20) }), req.body);
    const p = await db.query('SELECT user_id FROM retro_profiles WHERE anon_id=$1', [b.uid]);
    if (!p.rows[0]) throw notFound('Usuario');
    if (p.rows[0].user_id === user.id) throw badRequest('No puedes bloquearte a ti mismo');
    await db.query('INSERT INTO retro_blocks (blocker_id, blocked_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [user.id, p.rows[0].user_id]);
    hub.refreshRetroBlocks(user.id);
    return { ok: true };
  });

  app.delete('/blocks/:uid', async (req) => {
    const user = await app.requireAuth(req);
    const { uid } = parse(z.object({ uid: z.string().min(4).max(20) }), req.params);
    await db.query(
      'DELETE FROM retro_blocks WHERE blocker_id=$1 AND blocked_id=(SELECT user_id FROM retro_profiles WHERE anon_id=$2)',
      [user.id, uid],
    );
    hub.refreshRetroBlocks(user.id);
    return { ok: true };
  });
}
