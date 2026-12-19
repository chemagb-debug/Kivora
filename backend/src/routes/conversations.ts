import type { FastifyInstance } from 'fastify';
import { parse, z } from '../validate.js';
import { badRequest, forbidden, notFound } from '../errors.js';
import { message as serializeMessage, publicUser } from '../serializers.js';
import type { Db } from '../db.js';

const MAX_GROUP = 256;
const uuidParam = z.object({ id: z.uuid() });

async function membership(db: Db, convId: string, userId: string) {
  const r = await db.query(
    `SELECT c.*, m.role FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id
     WHERE c.id=$1 AND m.user_id=$2`,
    [convId, userId],
  );
  if (!r.rows[0]) throw notFound('Conversación');
  return r.rows[0];
}

async function isBlockedBetween(db: Db, a: string, b: string) {
  const r = await db.query(
    'SELECT 1 FROM blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1)',
    [a, b],
  );
  return (r.rowCount ?? 0) > 0;
}

export async function loadConversations(db: Db, userId: string, onlyId?: string) {
  const convs = await db.query(
    `SELECT c.*, m.role AS my_role, m.last_read_at,
       (SELECT row_to_json(x) FROM (
          SELECT id, sender_id, kind, CASE WHEN deleted_at IS NULL THEN body ELSE '' END AS body,
                 deleted_at IS NOT NULL AS deleted, created_at
          FROM messages WHERE conversation_id=c.id ORDER BY id DESC LIMIT 1) x) AS last_message,
       (SELECT count(*)::int FROM messages WHERE conversation_id=c.id AND created_at > m.last_read_at
          AND sender_id IS DISTINCT FROM $1 AND deleted_at IS NULL) AS unread
     FROM conversation_members m JOIN conversations c ON c.id=m.conversation_id
     WHERE m.user_id=$1 AND ($2::uuid IS NULL OR c.id=$2)
     ORDER BY c.last_message_at DESC`,
    [userId, onlyId ?? null],
  );
  const ids = convs.rows.map((c) => c.id);
  const members = ids.length
    ? await db.query(
        `SELECT m.conversation_id, m.role, u.* FROM conversation_members m JOIN users u ON u.id=m.user_id
         WHERE m.conversation_id = ANY($1::uuid[]) ORDER BY m.joined_at`,
        [ids],
      )
    : { rows: [] as any[] };
  const byConv = new Map<string, any[]>();
  for (const m of members.rows) {
    if (!byConv.has(m.conversation_id)) byConv.set(m.conversation_id, []);
    byConv.get(m.conversation_id)!.push({ ...publicUser(m), role: m.role });
  }
  return convs.rows.map((c) => ({
    id: c.id,
    kind: c.kind,
    title: c.title,
    description: c.description,
    myRole: c.my_role,
    members: byConv.get(c.id) ?? [],
    lastMessage: c.last_message
      ? { id: String(c.last_message.id), senderId: c.last_message.sender_id, kind: c.last_message.kind, body: c.last_message.body, deleted: c.last_message.deleted, createdAt: c.last_message.created_at }
      : null,
    unread: c.unread,
    createdAt: c.created_at,
    lastMessageAt: c.last_message_at,
  }));
}

export async function conversationRoutes(app: FastifyInstance) {
  const { db, hub } = app;

  async function insertMessage(convId: string, senderId: string | null, body: string, kind: 'text' | 'system' = 'text', replyToId?: string | null) {
    const r = await db.query(
      `WITH ins AS (
         INSERT INTO messages (conversation_id, sender_id, body, kind, reply_to_id) VALUES ($1,$2,$3,$4,$5) RETURNING *
       ), upd AS (
         UPDATE conversations SET last_message_at = now() WHERE id=$1
       )
       SELECT ins.*, r.sender_id AS reply_sender_id, r.body AS reply_body, r.deleted_at AS reply_deleted_at
       FROM ins LEFT JOIN messages r ON r.id = ins.reply_to_id`,
      [convId, senderId, body, kind, replyToId ?? null],
    );
    if (senderId) {
      await db.query('UPDATE conversation_members SET last_read_at=now() WHERE conversation_id=$1 AND user_id=$2', [convId, senderId]);
    }
    const msg = serializeMessage(r.rows[0]);
    await hub.sendToConversation(convId, { type: 'chat.message', conversationId: convId, message: msg });
    return msg;
  }

  async function displayName(userId: string) {
    const r = await db.query('SELECT display_name FROM users WHERE id=$1', [userId]);
    return r.rows[0]?.display_name ?? 'Alguien';
  }

  app.get('/conversations', async (req) => {
    const user = await app.requireAuth(req);
    return { conversations: await loadConversations(db, user.id) };
  });

  app.get('/conversations/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    const [c] = await loadConversations(db, user.id, id);
    if (!c) throw notFound('Conversación');
    return { conversation: c };
  });

  // Abre (o recupera) un chat individual con un usuario
  app.post('/conversations/direct', async (req) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({ userId: z.uuid() }), req.body);
    if (b.userId === user.id) throw badRequest('No puedes abrir un chat contigo mismo');
    const t = await db.query('SELECT id FROM users WHERE id=$1', [b.userId]);
    if (!t.rowCount) throw notFound('Usuario');
    if (await isBlockedBetween(db, user.id, b.userId)) throw forbidden('No puedes escribir a este usuario');
    // Se exige que el iniciador lo tenga como contacto: evita spam de desconocidos en PRIVATE.
    const isContact = await db.query('SELECT 1 FROM contacts WHERE owner_id=$1 AND contact_id=$2', [user.id, b.userId]);
    const existing = await db.query('SELECT id FROM conversations WHERE direct_key=$1', [[user.id, b.userId].sort().join(':')]);
    if (!existing.rowCount && !isContact.rowCount) throw forbidden('Añade primero a este usuario a tus contactos');
    let convId = existing.rows[0]?.id;
    if (!convId) {
      const client = await db.connect();
      try {
        await client.query('BEGIN');
        const c = await client.query(
          `INSERT INTO conversations (kind, direct_key, created_by) VALUES ('direct',$1,$2)
           ON CONFLICT (direct_key) DO UPDATE SET direct_key = EXCLUDED.direct_key RETURNING id`,
          [[user.id, b.userId].sort().join(':'), user.id],
        );
        convId = c.rows[0].id;
        await client.query(
          `INSERT INTO conversation_members (conversation_id, user_id, role) VALUES ($1,$2,'member'),($1,$3,'member') ON CONFLICT DO NOTHING`,
          [convId, user.id, b.userId],
        );
        await client.query('COMMIT');
      } catch (e) {
        await client.query('ROLLBACK');
        throw e;
      } finally {
        client.release();
      }
    }
    const [c] = await loadConversations(db, user.id, convId);
    return { conversation: c };
  });

  app.post('/conversations/group', async (req, reply) => {
    const user = await app.requireAuth(req);
    const b = parse(z.object({
      title: z.string().trim().min(1).max(80),
      description: z.string().max(500).optional(),
      memberIds: z.array(z.uuid()).max(MAX_GROUP - 1).default([]),
    }), req.body);
    const memberIds = [...new Set(b.memberIds.filter((m) => m !== user.id))];
    if (memberIds.length) {
      const ok = await db.query(
        `SELECT contact_id FROM contacts WHERE owner_id=$1 AND contact_id = ANY($2::uuid[])
         AND NOT EXISTS (SELECT 1 FROM blocks WHERE blocker_id=contact_id AND blocked_id=$1)`,
        [user.id, memberIds],
      );
      if (ok.rowCount !== memberIds.length) throw badRequest('Solo puedes añadir a tus contactos');
    }
    const client = await db.connect();
    let convId: string;
    try {
      await client.query('BEGIN');
      const c = await client.query(
        `INSERT INTO conversations (kind, title, description, created_by) VALUES ('group',$1,$2,$3) RETURNING id`,
        [b.title, b.description ?? '', user.id],
      );
      convId = c.rows[0].id;
      await client.query(`INSERT INTO conversation_members (conversation_id, user_id, role) VALUES ($1,$2,'owner')`, [convId, user.id]);
      if (memberIds.length) {
        await client.query(
          `INSERT INTO conversation_members (conversation_id, user_id, role) SELECT $1, unnest($2::uuid[]), 'member'`,
          [convId, memberIds],
        );
      }
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }
    await insertMessage(convId, null, `${await displayName(user.id)} creó el grupo «${b.title}»`, 'system');
    const [conv] = await loadConversations(db, user.id, convId);
    reply.status(201);
    return { conversation: conv };
  });

  app.patch('/conversations/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    const b = parse(z.object({ title: z.string().trim().min(1).max(80).optional(), description: z.string().max(500).optional() }), req.body);
    const c = await membership(db, id, user.id);
    if (c.kind !== 'group') throw badRequest('Solo los grupos tienen título');
    if (!['owner', 'admin'].includes(c.role)) throw forbidden('Solo administradores del grupo');
    await db.query('UPDATE conversations SET title=COALESCE($2,title), description=COALESCE($3,description) WHERE id=$1', [id, b.title ?? null, b.description ?? null]);
    if (b.title && b.title !== c.title) await insertMessage(id, null, `${await displayName(user.id)} cambió el nombre a «${b.title}»`, 'system');
    await hub.sendToConversation(id, { type: 'chat.conversation.updated', conversationId: id });
    const [conv] = await loadConversations(db, user.id, id);
    return { conversation: conv };
  });

  app.post('/conversations/:id/members', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    const b = parse(z.object({ userIds: z.array(z.uuid()).min(1).max(50) }), req.body);
    const c = await membership(db, id, user.id);
    if (c.kind !== 'group') throw badRequest('No se pueden añadir miembros a un chat individual');
    if (!['owner', 'admin'].includes(c.role)) throw forbidden('Solo administradores del grupo');
    const count = await db.query('SELECT count(*)::int AS n FROM conversation_members WHERE conversation_id=$1', [id]);
    if (count.rows[0].n + b.userIds.length > MAX_GROUP) throw badRequest(`Máximo ${MAX_GROUP} miembros`);
    const ok = await db.query(
      `SELECT u.id, u.display_name FROM contacts c JOIN users u ON u.id=c.contact_id
       WHERE c.owner_id=$1 AND c.contact_id = ANY($2::uuid[])
       AND NOT EXISTS (SELECT 1 FROM blocks WHERE blocker_id=c.contact_id AND blocked_id=$1)`,
      [user.id, b.userIds],
    );
    if (ok.rowCount !== new Set(b.userIds).size) throw badRequest('Solo puedes añadir a tus contactos');
    const added = await db.query(
      `INSERT INTO conversation_members (conversation_id, user_id) SELECT $1, unnest($2::uuid[]) ON CONFLICT DO NOTHING RETURNING user_id`,
      [id, b.userIds],
    );
    const names = ok.rows.filter((r) => added.rows.some((a) => a.user_id === r.id)).map((r) => r.display_name);
    if (names.length) await insertMessage(id, null, `${await displayName(user.id)} añadió a ${names.join(', ')}`, 'system');
    await hub.sendToConversation(id, { type: 'chat.conversation.updated', conversationId: id });
    const [conv] = await loadConversations(db, user.id, id);
    return { conversation: conv };
  });

  // Quitar a alguien (admins) o salir del grupo (uno mismo)
  app.delete('/conversations/:id/members/:userId', async (req) => {
    const user = await app.requireAuth(req);
    const p = parse(z.object({ id: z.uuid(), userId: z.uuid() }), req.params);
    const c = await membership(db, p.id, user.id);
    if (c.kind !== 'group') throw badRequest('No se puede salir de un chat individual');
    const self = p.userId === user.id;
    if (!self) {
      if (!['owner', 'admin'].includes(c.role)) throw forbidden('Solo administradores del grupo');
      const t = await db.query('SELECT role FROM conversation_members WHERE conversation_id=$1 AND user_id=$2', [p.id, p.userId]);
      if (!t.rows[0]) throw notFound('Miembro');
      if (t.rows[0].role === 'owner') throw forbidden('No se puede expulsar al propietario');
    }
    const name = await displayName(p.userId);
    await hub.sendToConversation(p.id, { type: 'chat.conversation.updated', conversationId: p.id });
    await db.query('DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2', [p.id, p.userId]);
    const left = await db.query('SELECT user_id, role FROM conversation_members WHERE conversation_id=$1 ORDER BY (role=\'admin\') DESC, joined_at', [p.id]);
    if (!left.rowCount) {
      await db.query('DELETE FROM conversations WHERE id=$1', [p.id]);
      return { ok: true };
    }
    if (self && c.role === 'owner') {
      await db.query(`UPDATE conversation_members SET role='owner' WHERE conversation_id=$1 AND user_id=$2`, [p.id, left.rows[0].user_id]);
    }
    await insertMessage(p.id, null, self ? `${name} salió del grupo` : `${await displayName(user.id)} quitó a ${name}`, 'system');
    await hub.sendToConversation(p.id, { type: 'chat.conversation.updated', conversationId: p.id });
    return { ok: true };
  });

  app.put('/conversations/:id/members/:userId/role', async (req) => {
    const user = await app.requireAuth(req);
    const p = parse(z.object({ id: z.uuid(), userId: z.uuid() }), req.params);
    const b = parse(z.object({ role: z.enum(['admin', 'member']) }), req.body);
    const c = await membership(db, p.id, user.id);
    if (c.role !== 'owner') throw forbidden('Solo el propietario puede cambiar roles');
    if (p.userId === user.id) throw badRequest('No puedes cambiar tu propio rol');
    const r = await db.query('UPDATE conversation_members SET role=$3 WHERE conversation_id=$1 AND user_id=$2', [p.id, p.userId, b.role]);
    if (!r.rowCount) throw notFound('Miembro');
    await hub.sendToConversation(p.id, { type: 'chat.conversation.updated', conversationId: p.id });
    return { ok: true };
  });

  app.get('/conversations/:id/messages', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    const q = parse(z.object({ before: z.string().regex(/^\d+$/).optional(), limit: z.coerce.number().int().min(1).max(100).default(50) }), req.query);
    await membership(db, id, user.id);
    const r = await db.query(
      `SELECT m.*, r.sender_id AS reply_sender_id, r.body AS reply_body, r.deleted_at AS reply_deleted_at
       FROM messages m LEFT JOIN messages r ON r.id = m.reply_to_id
       WHERE m.conversation_id=$1 AND ($2::bigint IS NULL OR m.id < $2)
       ORDER BY m.id DESC LIMIT $3`,
      [id, q.before ?? null, q.limit],
    );
    return { messages: r.rows.map(serializeMessage).reverse(), hasMore: r.rowCount === q.limit };
  });

  app.post('/conversations/:id/messages', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    const b = parse(z.object({ body: z.string().trim().min(1).max(4000), replyToId: z.string().regex(/^\d+$/).nullish() }), req.body);
    const c = await membership(db, id, user.id);
    if (c.kind === 'direct') {
      const other = await db.query('SELECT user_id FROM conversation_members WHERE conversation_id=$1 AND user_id<>$2', [id, user.id]);
      if (other.rows[0] && (await isBlockedBetween(db, user.id, other.rows[0].user_id))) throw forbidden('No puedes escribir a este usuario');
    }
    if (b.replyToId) {
      const r = await db.query('SELECT 1 FROM messages WHERE id=$1 AND conversation_id=$2', [b.replyToId, id]);
      if (!r.rowCount) throw badRequest('El mensaje citado no existe');
    }
    reply.status(201);
    return { message: await insertMessage(id, user.id, b.body, 'text', b.replyToId) };
  });

  app.post('/conversations/:id/read', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(uuidParam, req.params);
    await membership(db, id, user.id);
    await db.query('UPDATE conversation_members SET last_read_at=now() WHERE conversation_id=$1 AND user_id=$2', [id, user.id]);
    return { ok: true };
  });

  async function ownMessage(msgId: string, userId: string) {
    const r = await db.query(
      `SELECT m.* FROM messages m JOIN conversation_members cm ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
       WHERE m.id=$1`,
      [msgId, userId],
    );
    const m = r.rows[0];
    if (!m) throw notFound('Mensaje');
    if (m.sender_id !== userId) throw forbidden('Solo puedes modificar tus mensajes');
    if (m.deleted_at) throw badRequest('El mensaje está eliminado');
    return m;
  }

  async function reloadAndBroadcast(msgId: string) {
    const r = await db.query(
      `SELECT m.*, r.sender_id AS reply_sender_id, r.body AS reply_body, r.deleted_at AS reply_deleted_at
       FROM messages m LEFT JOIN messages r ON r.id = m.reply_to_id WHERE m.id=$1`,
      [msgId],
    );
    const msg = serializeMessage(r.rows[0]);
    await hub.sendToConversation(msg.conversationId, { type: 'chat.message.updated', conversationId: msg.conversationId, message: msg });
    return msg;
  }

  app.patch('/messages/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.string().regex(/^\d+$/) }), req.params);
    const b = parse(z.object({ body: z.string().trim().min(1).max(4000) }), req.body);
    await ownMessage(id, user.id);
    await db.query('UPDATE messages SET body=$2, edited_at=now() WHERE id=$1', [id, b.body]);
    return { message: await reloadAndBroadcast(id) };
  });

  app.delete('/messages/:id', async (req) => {
    const user = await app.requireAuth(req);
    const { id } = parse(z.object({ id: z.string().regex(/^\d+$/) }), req.params);
    await ownMessage(id, user.id);
    // Se borra el contenido; queda el hueco "mensaje eliminado" para no romper el hilo.
    await db.query(`UPDATE messages SET body='', deleted_at=now() WHERE id=$1`, [id]);
    return { message: await reloadAndBroadcast(id) };
  });
}
