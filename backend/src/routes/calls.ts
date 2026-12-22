import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { notFound } from '../errors.js';

export async function callRoutes(app: FastifyInstance) {
  // Servidores STUN/TURN para WebRTC. Las credenciales TURN son temporales y propias de cada usuario.
  app.get('/ice-servers', async (req) => {
    const user = await app.requireAuth(req);
    return app.calls.iceServers(user.id);
  });

  // Historial de llamadas de una conversación
  app.get('/history/:conversationId', async (req) => {
    const user = await app.requireAuth(req);
    const { conversationId } = parse(z.object({ conversationId: z.uuid() }), req.params);
    const m = await app.db.query('SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2', [conversationId, user.id]);
    if (!m.rowCount) throw notFound('Conversación');
    const r = await app.db.query(
      `SELECT id, caller_id, callee_id, media, status, created_at, answered_at, ended_at FROM calls
       WHERE conversation_id=$1 ORDER BY created_at DESC LIMIT 50`,
      [conversationId],
    );
    return {
      calls: r.rows.map((c) => ({
        id: c.id, callerId: c.caller_id, calleeId: c.callee_id, media: c.media, status: c.status,
        createdAt: c.created_at, answeredAt: c.answered_at, endedAt: c.ended_at,
      })),
    };
  });
}
