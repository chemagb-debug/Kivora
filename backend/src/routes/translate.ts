import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { badRequest, notFound } from '../errors.js';
import { LANGUAGES, translate } from '../translate.js';

export async function translateRoutes(app: FastifyInstance) {
  const { db, cfg } = app;

  // El usuario pide traducir un mensaje concreto que puede ver. Nada se traduce automáticamente.
  app.post('/messages/:id/translate', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.string().regex(/^\d+$/) }), req.params);
    const b = parse(z.object({ target: z.enum(LANGUAGES) }), req.body);
    const r = await db.query(
      `SELECT m.body, m.deleted_at FROM messages m
       JOIN conversation_members cm ON cm.conversation_id=m.conversation_id AND cm.user_id=$2 WHERE m.id=$1`,
      [id, user.id],
    );
    const m = r.rows[0];
    if (!m) throw notFound('Mensaje');
    if (m.deleted_at || !m.body.trim()) throw badRequest('No hay texto que traducir');
    const out = await translate(cfg, m.body, b.target);
    return { translation: { messageId: id, target: b.target, text: out.text, detectedSource: out.detected, provider: cfg.translation.provider } };
  });

  app.get('/translate/languages', async () => ({ provider: cfg.translation.provider, languages: LANGUAGES }));
}
