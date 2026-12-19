import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { badRequest, notFound } from '../errors.js';
import { publicUser } from '../serializers.js';

export const INTERESTS = [
  'musica', 'viajes', 'ciencia', 'tecnologia', 'deportes', 'entretenimiento',
  'gastronomia', 'gaming', 'cine', 'arte', 'humor', 'actualidad', 'moda', 'naturaleza',
] as const;

export async function worldRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get('/world/interests', async () => ({ interests: INTERESTS }));

  app.get('/me/interests', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query('SELECT interest FROM user_interests WHERE user_id=$1 ORDER BY interest', [user.id]);
    return { interests: r.rows.map((x) => x.interest) };
  });

  app.put('/me/interests', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ interests: z.array(z.enum(INTERESTS)).max(INTERESTS.length) }), req.body);
    const client = await db.connect();
    try {
      await client.query('BEGIN');
      await client.query('DELETE FROM user_interests WHERE user_id=$1', [user.id]);
      if (b.interests.length) {
        await client.query('INSERT INTO user_interests (user_id, interest) SELECT $1, unnest($2::text[]) ON CONFLICT DO NOTHING', [user.id, b.interests]);
      }
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }
    return { interests: [...new Set(b.interests)].sort() };
  });

  // Búsqueda de personas por nombre o @id (solo perfiles públicos)
  app.get('/users/search', async (req) => {
    const user = await app.requireAuth(req);
    const q = parse(z.object({ q: z.string().trim().min(1).max(40) }), req.query);
    const term = q.q.replace(/^@/, '').replace(/[%_\\]/g, (c) => '\\' + c);
    const r = await db.query(
      `SELECT u.* FROM users u
       WHERE u.id <> $1 AND u.is_public
         AND (u.kivora_id ILIKE $2 || '%' OR u.display_name ILIKE '%' || $2 || '%')
         AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.blocker_id=u.id AND b.blocked_id=$1)
       ORDER BY (lower(u.kivora_id::text) = lower($2)) DESC, u.display_name LIMIT 30`,
      [user.id, term],
    );
    return { users: r.rows.map(publicUser) };
  });

  /**
   * Descubrimiento de perfiles. Deliberadamente NO ordena por número de seguidores:
   * mezcla afinidad de intereses, actividad reciente y novedad para que una cuenta con
   * cero seguidores tenga las mismas opciones de aparecer.
   */
  app.get('/world/discover', async (req) => {
    const user = await app.requireAuth(req);
    const q = parse(z.object({ interest: z.enum(INTERESTS).optional() }), req.query);
    const r = await db.query(
      `WITH mine AS (SELECT interest FROM user_interests WHERE user_id=$1)
       SELECT u.*,
         (SELECT count(*)::int FROM user_interests ui WHERE ui.user_id=u.id AND ui.interest IN (SELECT interest FROM mine)) AS affinity,
         ARRAY(SELECT interest FROM user_interests ui WHERE ui.user_id=u.id ORDER BY interest) AS interests
       FROM users u
       WHERE u.id <> $1 AND u.is_public
         AND NOT EXISTS (SELECT 1 FROM follows f WHERE f.follower_id=$1 AND f.followee_id=u.id)
         AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id=u.id AND b.blocked_id=$1) OR (b.blocker_id=$1 AND b.blocked_id=u.id))
         AND ($2::text IS NULL OR EXISTS (SELECT 1 FROM user_interests ui WHERE ui.user_id=u.id AND ui.interest=$2))
       ORDER BY
         (SELECT count(*) FROM user_interests ui WHERE ui.user_id=u.id AND ui.interest IN (SELECT interest FROM mine)) * 2
         + CASE WHEN u.created_at > now() - interval '14 days' THEN 1.5 ELSE 0 END
         + random() * 2 DESC
       LIMIT 30`,
      [user.id, q.interest ?? null],
    );
    return { users: r.rows.map((u) => ({ ...publicUser(u), interests: u.interests, affinity: u.affinity })) };
  });

  app.get<{ Params: { kivoraId: string } }>('/users/:kivoraId', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT u.*,
         (SELECT count(*)::int FROM follows WHERE followee_id=u.id) AS followers,
         (SELECT count(*)::int FROM follows WHERE follower_id=u.id) AS following,
         EXISTS(SELECT 1 FROM follows WHERE follower_id=$2 AND followee_id=u.id) AS is_following,
         EXISTS(SELECT 1 FROM follows WHERE follower_id=u.id AND followee_id=$2) AS follows_you,
         EXISTS(SELECT 1 FROM contacts WHERE owner_id=$2 AND contact_id=u.id) AS is_contact,
         EXISTS(SELECT 1 FROM blocks WHERE blocker_id=$2 AND blocked_id=u.id) AS blocked_by_me,
         ARRAY(SELECT interest FROM user_interests ui WHERE ui.user_id=u.id ORDER BY interest) AS interests
       FROM users u WHERE u.kivora_id=$1
         AND NOT EXISTS (SELECT 1 FROM blocks b WHERE b.blocker_id=u.id AND b.blocked_id=$2)`,
      [req.params.kivoraId.replace(/^@/, ''), user.id],
    );
    const u = r.rows[0];
    if (!u || (!u.is_public && u.id !== user.id && !u.is_contact)) throw notFound('Perfil');
    return {
      profile: {
        ...publicUser(u),
        isPublic: u.is_public,
        interests: u.interests,
        followers: u.followers,
        following: u.following,
        isFollowing: u.is_following,
        followsYou: u.follows_you,
        isContact: u.is_contact,
        blockedByMe: u.blocked_by_me,
        isMe: u.id === user.id,
        joinedAt: u.created_at,
      },
    };
  });

  app.post<{ Params: { kivoraId: string } }>('/users/:kivoraId/follow', async (req) => {
    const user = await app.requireAuth(req);
    const t = await db.query(
      `SELECT id, is_public FROM users WHERE kivora_id=$1
       AND NOT EXISTS (SELECT 1 FROM blocks b WHERE (b.blocker_id=users.id AND b.blocked_id=$2) OR (b.blocker_id=$2 AND b.blocked_id=users.id))`,
      [req.params.kivoraId.replace(/^@/, ''), user.id],
    );
    const target = t.rows[0];
    if (!target || !target.is_public) throw notFound('Perfil');
    if (target.id === user.id) throw badRequest('No puedes seguirte a ti mismo');
    await db.query('INSERT INTO follows (follower_id, followee_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [user.id, target.id]);
    app.hub.sendToUser(target.id, { type: 'world.follow', followerId: user.id });
    return { ok: true };
  });

  app.delete<{ Params: { kivoraId: string } }>('/users/:kivoraId/follow', async (req) => {
    const user = await app.requireAuth(req);
    await db.query(
      'DELETE FROM follows WHERE follower_id=$1 AND followee_id=(SELECT id FROM users WHERE kivora_id=$2)',
      [user.id, req.params.kivoraId.replace(/^@/, '')],
    );
    return { ok: true };
  });

  app.get<{ Params: { kivoraId: string } }>('/users/:kivoraId/followers', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT u.* FROM follows f JOIN users u ON u.id=f.follower_id
       WHERE f.followee_id=(SELECT id FROM users WHERE kivora_id=$1 AND (is_public OR id=$2)) AND u.is_public
       ORDER BY f.created_at DESC LIMIT 100`,
      [req.params.kivoraId.replace(/^@/, ''), user.id],
    );
    return { users: r.rows.map(publicUser) };
  });

  app.get<{ Params: { kivoraId: string } }>('/users/:kivoraId/following', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT u.* FROM follows f JOIN users u ON u.id=f.followee_id
       WHERE f.follower_id=(SELECT id FROM users WHERE kivora_id=$1 AND (is_public OR id=$2)) AND u.is_public
       ORDER BY f.created_at DESC LIMIT 100`,
      [req.params.kivoraId.replace(/^@/, ''), user.id],
    );
    return { users: r.rows.map(publicUser) };
  });
}
