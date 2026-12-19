import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { badRequest, notFound } from '../errors.js';
import { publicUser } from '../serializers.js';

export async function contactRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get('/contacts', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query(
      `SELECT u.*, c.alias, c.created_at AS added_at,
              EXISTS(SELECT 1 FROM contacts x WHERE x.owner_id=u.id AND x.contact_id=$1) AS mutual
       FROM contacts c JOIN users u ON u.id = c.contact_id
       WHERE c.owner_id=$1 ORDER BY COALESCE(c.alias, u.display_name)`,
      [user.id],
    );
    return { contacts: r.rows.map((u) => ({ ...publicUser(u), alias: u.alias, mutual: u.mutual, addedAt: u.added_at })) };
  });

  // Añadir por ID de KIVORA: nadie necesita conocer tu teléfono ni tu email.
  app.post('/contacts', async (req, reply) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ kivoraId: z.string().min(1).max(40), alias: z.string().max(60).optional() }), req.body);
    const handle = b.kivoraId.replace(/^@/, '');
    const r = await db.query('SELECT * FROM users WHERE kivora_id=$1', [handle]);
    const target = r.rows[0];
    if (!target) throw notFound('Usuario');
    if (target.id === user.id) throw badRequest('No puedes añadirte a ti mismo');
    await db.query(
      `INSERT INTO contacts (owner_id, contact_id, alias) VALUES ($1,$2,$3)
       ON CONFLICT (owner_id, contact_id) DO UPDATE SET alias = EXCLUDED.alias`,
      [user.id, target.id, b.alias ?? null],
    );
    reply.status(201);
    return { contact: { ...publicUser(target), alias: b.alias ?? null } };
  });

  app.delete<{ Params: { userId: string } }>('/contacts/:userId', async (req) => {
    const user = await app.requireAuth(req);
    await db.query('DELETE FROM contacts WHERE owner_id=$1 AND contact_id=$2', [user.id, req.params.userId]);
    return { ok: true };
  });

  app.get('/blocks', async (req) => {
    const user = await app.requireAuth(req);
    const r = await db.query('SELECT u.* FROM blocks b JOIN users u ON u.id=b.blocked_id WHERE b.blocker_id=$1', [user.id]);
    return { blocked: r.rows.map(publicUser) };
  });

  app.post('/blocks', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ userId: z.uuid() }), req.body);
    if (b.userId === user.id) throw badRequest('No puedes bloquearte a ti mismo');
    const t = await db.query('SELECT 1 FROM users WHERE id=$1', [b.userId]);
    if (!t.rowCount) throw notFound('Usuario');
    await db.query('INSERT INTO blocks (blocker_id, blocked_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [user.id, b.userId]);
    return { ok: true };
  });

  app.delete<{ Params: { userId: string } }>('/blocks/:userId', async (req) => {
    const user = await app.requireAuth(req);
    await db.query('DELETE FROM blocks WHERE blocker_id=$1 AND blocked_id=$2', [user.id, req.params.userId]);
    return { ok: true };
  });
}
