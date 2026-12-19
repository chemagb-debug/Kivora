import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { notFound } from '../errors.js';
import { ageFromBirthDate } from '../auth.js';

export async function adminRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get('/age-verification', async (req) => {
    await app.requireAdmin(req);
    const r = await db.query(
      `SELECT r.id, r.created_at, u.kivora_id, u.display_name, u.birth_date
       FROM age_verification_requests r JOIN users u ON u.id=r.user_id
       WHERE r.status='pending' ORDER BY r.created_at`,
    );
    return { requests: r.rows.map((x) => ({ id: x.id, createdAt: x.created_at, kivoraId: x.kivora_id, displayName: x.display_name, declaredAge: ageFromBirthDate(x.birth_date) })) };
  });

  app.post('/age-verification/:id/decide', async (req) => {
    const admin = await app.requireAdmin(req);
    const { id } = parse(z.object({ id: z.uuid() }), req.params);
    const b = parse(z.object({ approve: z.boolean() }), req.body);
    const r = await db.query(
      `UPDATE age_verification_requests SET status=$2, decided_at=now(), decided_by=$3 WHERE id=$1 AND status='pending' RETURNING user_id`,
      [id, b.approve ? 'approved' : 'rejected', admin.id],
    );
    if (!r.rows[0]) throw notFound('Solicitud');
    if (b.approve) await db.query(`UPDATE users SET age_verified_at=now(), age_verification_method='admin_review' WHERE id=$1`, [r.rows[0].user_id]);
    app.hub.sendToUser(r.rows[0].user_id, { type: 'age.verification', status: b.approve ? 'approved' : 'rejected' });
    return { ok: true };
  });

  app.get('/reports', async (req) => {
    await app.requireAdmin(req);
    const q = parse(z.object({ status: z.enum(['open', 'reviewing', 'closed']).default('open') }), req.query);
    const r = await db.query(
      `SELECT r.*, ru.kivora_id AS reporter, tu.kivora_id AS target, rr.name AS room_name
       FROM reports r LEFT JOIN users ru ON ru.id=r.reporter_id LEFT JOIN users tu ON tu.id=r.target_user_id
       LEFT JOIN retro_rooms rr ON rr.id=r.room_id
       WHERE r.status=$1 ORDER BY r.created_at DESC LIMIT 200`,
      [q.status],
    );
    return {
      reports: r.rows.map((x) => ({
        id: x.id, context: x.context, reason: x.reason, details: x.details, status: x.status,
        reporter: x.reporter, target: x.target, roomName: x.room_name, messageSnapshot: x.message_snapshot, createdAt: x.created_at,
      })),
    };
  });

  app.patch('/reports/:id', async (req) => {
    await app.requireAdmin(req);
    const { id } = parse(z.object({ id: z.string().regex(/^\d+$/) }), req.params);
    const b = parse(z.object({ status: z.enum(['open', 'reviewing', 'closed']) }), req.body);
    const r = await db.query('UPDATE reports SET status=$2 WHERE id=$1', [id, b.status]);
    if (!r.rowCount) throw notFound('Denuncia');
    return { ok: true };
  });
}
