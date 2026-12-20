import type { FastifyInstance } from 'fastify';
import { message as serializeMessage } from './serializers.js';

export type MessageKind = 'text' | 'system' | 'image' | 'video' | 'audio' | 'file' | 'call';

export const MSG_SELECT = `
  SELECT m.*, r.sender_id AS reply_sender_id, r.body AS reply_body, r.kind AS reply_kind, r.deleted_at AS reply_deleted_at,
         f.id AS f_id, f.kind AS f_kind, f.mime AS f_mime, f.size_bytes AS f_size_bytes, f.original_name AS f_original_name,
         f.duration_ms AS f_duration_ms, f.width AS f_width, f.height AS f_height
  FROM messages m
  LEFT JOIN messages r ON r.id = m.reply_to_id
  LEFT JOIN files f ON f.id = m.file_id AND f.deleted_at IS NULL`;

export async function loadMessage(app: FastifyInstance, id: string) {
  const r = await app.db.query(`${MSG_SELECT} WHERE m.id=$1`, [id]);
  return r.rows[0] ? serializeMessage(r.rows[0]) : null;
}

/** Inserta un mensaje, actualiza la conversación y lo reparte en tiempo real (y por push a quien no esté conectado). */
export async function insertMessage(
  app: FastifyInstance,
  convId: string,
  senderId: string | null,
  body: string,
  opts: { kind?: MessageKind; replyToId?: string | null; fileId?: string | null; meta?: unknown } = {},
) {
  const { db, hub } = app;
  const ins = await db.query(
    `WITH ins AS (
       INSERT INTO messages (conversation_id, sender_id, body, kind, reply_to_id, file_id, meta)
       VALUES ($1,$2,$3,$4,$5,$6,$7) RETURNING id
     ), upd AS (
       UPDATE conversations SET last_message_at = now() WHERE id=$1
     ) SELECT id FROM ins`,
    [convId, senderId, body, opts.kind ?? 'text', opts.replyToId ?? null, opts.fileId ?? null, opts.meta === undefined ? null : JSON.stringify(opts.meta)],
  );
  if (senderId) {
    await db.query('UPDATE conversation_members SET last_read_at=now() WHERE conversation_id=$1 AND user_id=$2', [convId, senderId]);
  }
  const msg = (await loadMessage(app, ins.rows[0].id))!;
  await hub.sendToConversation(convId, { type: 'chat.message', conversationId: convId, message: msg });
  if (msg.kind !== 'system') app.push.notifyMessage(convId, msg).catch((e) => app.log.warn({ err: e }, 'push falló'));
  return msg;
}

/** Texto corto para listas y notificaciones. */
export function previewText(kind: string, body: string) {
  switch (kind) {
    case 'image': return body ? `📷 ${body}` : '📷 Foto';
    case 'video': return body ? `🎬 ${body}` : '🎬 Vídeo';
    case 'audio': return '🎤 Nota de voz';
    case 'file': return body ? `📎 ${body}` : '📎 Archivo';
    case 'call': return body;
    default: return body;
  }
}
