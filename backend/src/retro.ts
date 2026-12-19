import type { Db } from './db.js';
import type { Config } from './config.js';
import { ageFromBirthDate, anonId } from './auth.js';
import { forbidden, notFound } from './errors.js';

export const RETRO_CATEGORIES = [
  'general', 'nocturno', 'relaciones', 'musica', 'viajes', 'misterio', 'debate',
  'tecnologia', 'gaming', 'cine', 'deportes', 'ciencia', 'amistad', 'idiomas', 'otros',
] as const;

export const RETRO_LANGUAGES = ['es', 'en', 'fr', 'it', 'pt', 'de', 'ar', 'ca', 'eu', 'gl', 'intl'] as const;

export const NICK_COLORS = [
  '#00E5FF', '#FF4FD8', '#FFE14F', '#7CFF4F', '#FF8A3D', '#B388FF', '#4FC3FF', '#FF5252', '#69F0AE', '#FFFFFF',
];

export interface RetroIdentity { userId: string; uid: string; nick: string; color: string; isAdmin: boolean }

/** Devuelve la identidad RETRO o lanza error si el usuario no cumple los requisitos. */
export async function requireRetroIdentity(db: Db, cfg: Config, userId: string): Promise<RetroIdentity> {
  const r = await db.query(
    `SELECT u.birth_date, u.age_verified_at, u.is_admin, p.nick, p.color, p.anon_id
     FROM users u LEFT JOIN retro_profiles p ON p.user_id=u.id WHERE u.id=$1`,
    [userId],
  );
  const u = r.rows[0];
  if (!u) throw notFound('Usuario');
  if (ageFromBirthDate(u.birth_date) < 18) throw forbidden('KIVORA RETRO es solo para mayores de 18 años');
  if (!u.age_verified_at) throw Object.assign(forbidden('Necesitas verificar tu mayoría de edad para entrar en RETRO'), { code: 'age_verification_required' });
  if (!u.nick) throw Object.assign(forbidden('Elige un nick para entrar en RETRO'), { code: 'nick_required' });
  return { userId, uid: u.anon_id ?? anonId(cfg, userId), nick: u.nick, color: u.color, isAdmin: u.is_admin };
}

export async function isRoomMod(db: Db, roomId: string, userId: string, isAdmin = false) {
  if (isAdmin) return true;
  const r = await db.query(
    `SELECT 1 FROM retro_rooms WHERE id=$1 AND created_by=$2
     UNION ALL SELECT 1 FROM retro_room_mods WHERE room_id=$1 AND user_id=$2`,
    [roomId, userId],
  );
  return (r.rowCount ?? 0) > 0;
}

export async function activeSanction(db: Db, roomId: string, userId: string, kind: 'kick' | 'mute') {
  const r = await db.query(
    `SELECT until, reason FROM retro_sanctions WHERE room_id=$1 AND user_id=$2 AND kind=$3 AND until > now()
     ORDER BY until DESC LIMIT 1`,
    [roomId, userId, kind],
  );
  return r.rows[0] as { until: Date; reason: string } | undefined;
}

export function serializeRetroMessage(m: any) {
  return {
    id: m.id,
    roomId: m.room_id,
    uid: m.anon_id ?? null,
    nick: m.nick,
    color: m.color,
    body: m.body,
    kind: m.kind,
    replyTo: m.reply_to_id ? { id: m.reply_to_id, nick: m.reply_nick ?? '', body: m.reply_body ?? '' } : null,
    createdAt: m.created_at,
  };
}

export async function recentRetroMessages(db: Db, roomId: string, limit = 50, excludeUserIds: string[] = []) {
  const r = await db.query(
    `SELECT m.*, p.anon_id, rm.nick AS reply_nick, rm.body AS reply_body
     FROM retro_messages m
     LEFT JOIN retro_profiles p ON p.user_id = m.user_id
     LEFT JOIN retro_messages rm ON rm.id = m.reply_to_id AND rm.room_id = m.room_id
     WHERE m.room_id=$1 AND (m.user_id IS NULL OR NOT (m.user_id = ANY($3::uuid[])))
     ORDER BY m.id DESC LIMIT $2`,
    [roomId, limit, excludeUserIds],
  );
  return r.rows.map(serializeRetroMessage).reverse();
}

/** Retención limitada: borra mensajes RETRO antiguos y salas temporales caducadas. */
export async function purgeRetro(db: Db, retentionDays: number) {
  const m = await db.query(`DELETE FROM retro_messages WHERE created_at < now() - ($1 || ' days')::interval`, [String(retentionDays)]);
  const r = await db.query(`DELETE FROM retro_rooms WHERE expires_at IS NOT NULL AND expires_at < now() RETURNING id`);
  await db.query(`DELETE FROM retro_sanctions WHERE until < now() - interval '1 day'`);
  return { messages: m.rowCount ?? 0, rooms: r.rows.map((x) => x.id as string) };
}
