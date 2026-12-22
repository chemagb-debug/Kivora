import type { WebSocket } from 'ws';
import type { FastifyBaseLogger } from 'fastify';
import type { Config } from '../config.js';
import type { Db } from '../db.js';
import { verifyPassword } from '../auth.js';
import { ApiError } from '../errors.js';
import {
  activeSanction, isRoomMod, recentRetroMessages, requireRetroIdentity, serializeRetroMessage, type RetroIdentity,
} from '../retro.js';

export interface Conn {
  id: number;
  ws: WebSocket;
  userId: string;
  sid: string;
  rooms: Set<string>;
}

interface RoomMember { conn: Conn; identity: RetroIdentity; isMod: boolean }

/**
 * Hub de tiempo real en memoria (una instancia). Para escalar horizontalmente se sustituye
 * el reparto local por Redis Pub/Sub o NATS manteniendo esta misma interfaz (ver docs/ARCHITECTURE.md).
 */
export class Hub {
  private nextId = 1;
  private byUser = new Map<string, Set<Conn>>();
  private rooms = new Map<string, Map<number, RoomMember>>();
  private retroBlocks = new Map<string, Set<string>>(); // userId -> usuarios bloqueados en RETRO
  private flood = new Map<string, number[]>();
  private removeHooks: ((c: Conn) => void)[] = [];

  constructor(private cfg: Config, private db: Db, private log: FastifyBaseLogger) {}

  // ---------- conexiones ----------
  add(ws: WebSocket, userId: string, sid: string): Conn {
    const conn: Conn = { id: this.nextId++, ws, userId, sid, rooms: new Set() };
    if (!this.byUser.has(userId)) this.byUser.set(userId, new Set());
    this.byUser.get(userId)!.add(conn);
    return conn;
  }

  onRemove(fn: (c: Conn) => void) {
    this.removeHooks.push(fn);
  }

  connsOf(userId: string): Conn[] {
    return [...(this.byUser.get(userId) ?? [])];
  }

  remove(conn: Conn) {
    for (const fn of this.removeHooks) {
      try { fn(conn); } catch (e) { this.log.warn({ err: e }, 'hook de desconexión falló'); }
    }
    for (const roomId of [...conn.rooms]) this.retroLeave(conn, roomId);
    const set = this.byUser.get(conn.userId);
    set?.delete(conn);
    if (set && set.size === 0) {
      this.byUser.delete(conn.userId);
      this.retroBlocks.delete(conn.userId);
      this.flood.delete(conn.userId);
    }
  }

  send(conn: Conn, event: unknown) {
    if (conn.ws.readyState === 1) conn.ws.send(JSON.stringify(event));
  }

  sendToUser(userId: string, event: unknown) {
    for (const c of this.byUser.get(userId) ?? []) this.send(c, event);
  }

  isOnline(userId: string) {
    return this.byUser.has(userId);
  }

  async sendToConversation(conversationId: string, event: unknown) {
    const r = await this.db.query('SELECT user_id FROM conversation_members WHERE conversation_id=$1', [conversationId]);
    for (const row of r.rows) this.sendToUser(row.user_id, event);
  }

  disconnectSession(sid: string) {
    for (const set of this.byUser.values()) {
      for (const c of set) if (c.sid === sid) c.ws.close(4001, 'session_revoked');
    }
  }

  disconnectUser(userId: string) {
    for (const c of this.byUser.get(userId) ?? []) c.ws.close(4001, 'account_deleted');
  }

  // ---------- RETRO ----------
  retroOnlineCount(roomId: string) {
    const room = this.rooms.get(roomId);
    if (!room) return 0;
    return new Set([...room.values()].map((m) => m.identity.userId)).size;
  }

  isInRetroRoom(userId: string, roomId: string) {
    const room = this.rooms.get(roomId);
    return !!room && [...room.values()].some((m) => m.identity.userId === userId);
  }

  private roomUsers(roomId: string) {
    const room = this.rooms.get(roomId);
    const seen = new Map<string, { uid: string; nick: string; color: string; isMod: boolean }>();
    for (const m of room?.values() ?? []) {
      seen.set(m.identity.userId, { uid: m.identity.uid, nick: m.identity.nick, color: m.identity.color, isMod: m.isMod });
    }
    return [...seen.values()].sort((a, b) => Number(b.isMod) - Number(a.isMod) || a.nick.localeCompare(b.nick));
  }

  private broadcastRoom(roomId: string, event: unknown, fromUserId?: string) {
    const room = this.rooms.get(roomId);
    if (!room) return;
    const payload = JSON.stringify(event);
    for (const m of room.values()) {
      if (fromUserId && this.retroBlocks.get(m.identity.userId)?.has(fromUserId)) continue;
      if (m.conn.ws.readyState === 1) m.conn.ws.send(payload);
    }
  }

  private async loadBlocks(userId: string) {
    const r = await this.db.query('SELECT blocked_id FROM retro_blocks WHERE blocker_id=$1', [userId]);
    this.retroBlocks.set(userId, new Set(r.rows.map((x) => x.blocked_id)));
  }

  async refreshRetroBlocks(userId: string) {
    if (this.byUser.has(userId)) await this.loadBlocks(userId);
  }

  async retroJoin(conn: Conn, roomId: string, opts: { password?: string; inviteCode?: string }) {
    const identity = await requireRetroIdentity(this.db, this.cfg, conn.userId);
    const r = await this.db.query('SELECT * FROM retro_rooms WHERE id=$1 AND (expires_at IS NULL OR expires_at > now())', [roomId]);
    const room = r.rows[0];
    if (!room) throw new ApiError(404, 'not_found', 'Sala no encontrada');
    const isMod = await isRoomMod(this.db, roomId, conn.userId, identity.isAdmin);
    const kick = await activeSanction(this.db, roomId, conn.userId, 'kick');
    if (kick && !identity.isAdmin) {
      throw new ApiError(403, 'kicked', `Estás expulsado de esta sala hasta las ${new Date(kick.until).toISOString()}`);
    }
    if (!isMod) {
      if (room.is_private) {
        const okInvite = opts.inviteCode && opts.inviteCode === room.invite_code;
        const okPass = room.password_hash && opts.password && (await verifyPassword(room.password_hash, opts.password));
        if (!okInvite && !okPass) throw new ApiError(403, 'invite_required', 'Sala privada: necesitas invitación');
      } else if (room.password_hash) {
        if (!opts.password || !(await verifyPassword(room.password_hash, opts.password))) {
          throw new ApiError(403, 'wrong_password', 'Contraseña de sala incorrecta');
        }
      }
    }
    const already = this.isInRetroRoom(conn.userId, roomId);
    if (!already && !isMod && this.retroOnlineCount(roomId) >= room.capacity) {
      throw new ApiError(403, 'room_full', 'La sala está llena');
    }
    if (!this.retroBlocks.has(conn.userId)) await this.loadBlocks(conn.userId);
    if (!this.rooms.has(roomId)) this.rooms.set(roomId, new Map());
    this.rooms.get(roomId)!.set(conn.id, { conn, identity, isMod });
    conn.rooms.add(roomId);
    const mute = await activeSanction(this.db, roomId, conn.userId, 'mute');
    this.send(conn, {
      type: 'retro.joined',
      roomId,
      room: { id: room.id, name: room.name, description: room.description, rules: room.rules, category: room.category, language: room.language, isPrivate: room.is_private, capacity: room.capacity, isOfficial: room.is_official, inviteCode: isMod ? room.invite_code : undefined },
      you: { uid: identity.uid, nick: identity.nick, color: identity.color, isMod, mutedUntil: mute?.until ?? null },
      users: this.roomUsers(roomId),
      history: await recentRetroMessages(this.db, roomId, 50, [...(this.retroBlocks.get(conn.userId) ?? [])]),
    });
    if (!already) {
      this.broadcastRoom(roomId, { type: 'retro.presence', roomId, action: 'join', user: { uid: identity.uid, nick: identity.nick, color: identity.color, isMod }, online: this.retroOnlineCount(roomId) });
    }
  }

  retroLeave(conn: Conn, roomId: string) {
    const room = this.rooms.get(roomId);
    const member = room?.get(conn.id);
    conn.rooms.delete(roomId);
    if (!room || !member) return;
    room.delete(conn.id);
    if (room.size === 0) this.rooms.delete(roomId);
    if (!this.isInRetroRoom(conn.userId, roomId)) {
      this.broadcastRoom(roomId, { type: 'retro.presence', roomId, action: 'leave', user: { uid: member.identity.uid, nick: member.identity.nick, color: member.identity.color, isMod: member.isMod }, online: this.retroOnlineCount(roomId) });
    }
  }

  private checkFlood(userId: string) {
    const now = Date.now();
    const arr = (this.flood.get(userId) ?? []).filter((t) => now - t < 5000);
    if (arr.length >= 5) throw new ApiError(429, 'flood', 'Vas muy rápido. Espera unos segundos.');
    arr.push(now);
    this.flood.set(userId, arr);
  }

  async retroSay(conn: Conn, roomId: string, rawBody: string, replyToId?: string) {
    const member = this.rooms.get(roomId)?.get(conn.id);
    if (!member) throw new ApiError(403, 'not_in_room', 'No estás en esta sala');
    let body = String(rawBody ?? '').replace(/\s+/g, ' ').trim();
    if (!body) return;
    if (body.length > 500) throw new ApiError(400, 'too_long', 'Máximo 500 caracteres');
    const mute = await activeSanction(this.db, roomId, conn.userId, 'mute');
    if (mute) throw new ApiError(403, 'muted', `Estás silenciado hasta las ${new Date(mute.until).toISOString()}`);
    this.checkFlood(conn.userId);
    let kind = 'text';
    if (body.toLowerCase().startsWith('/me ')) {
      kind = 'action';
      body = body.slice(4).trim();
    }
    const { identity } = member;
    const r = await this.db.query(
      `WITH ins AS (
         INSERT INTO retro_messages (room_id, user_id, nick, color, body, kind, reply_to_id)
         VALUES ($1,$2,$3,$4,$5,$6,(SELECT id FROM retro_messages WHERE id=$7::bigint AND room_id=$1))
         RETURNING *)
       SELECT ins.*, $8::text AS anon_id, rm.nick AS reply_nick, rm.body AS reply_body
       FROM ins LEFT JOIN retro_messages rm ON rm.id = ins.reply_to_id`,
      [roomId, conn.userId, identity.nick, identity.color, body, kind, replyToId ?? null, identity.uid],
    );
    this.broadcastRoom(roomId, { type: 'retro.message', roomId, message: serializeRetroMessage(r.rows[0]) }, conn.userId);
  }

  private async systemMessage(roomId: string, body: string) {
    const r = await this.db.query(
      `INSERT INTO retro_messages (room_id, user_id, nick, color, body, kind) VALUES ($1,NULL,'***','#9CA3AF',$2,'system') RETURNING *`,
      [roomId, body],
    );
    this.broadcastRoom(roomId, { type: 'retro.message', roomId, message: serializeRetroMessage(r.rows[0]) });
  }

  async retroMod(conn: Conn, roomId: string, action: string, targetUid: string, minutes?: number, reason = '') {
    const member = this.rooms.get(roomId)?.get(conn.id);
    if (!member) throw new ApiError(403, 'not_in_room', 'No estás en esta sala');
    if (!member.isMod) throw new ApiError(403, 'forbidden', 'Solo moderadores');
    const t = await this.db.query('SELECT p.user_id, p.nick, u.is_admin FROM retro_profiles p JOIN users u ON u.id=p.user_id WHERE p.anon_id=$1', [targetUid]);
    const target = t.rows[0];
    if (!target) throw new ApiError(404, 'not_found', 'Usuario no encontrado');
    if (target.user_id === conn.userId) throw new ApiError(400, 'bad_request', 'No puedes moderarte a ti mismo');
    const room = (await this.db.query('SELECT created_by FROM retro_rooms WHERE id=$1', [roomId])).rows[0];
    if (!room) throw new ApiError(404, 'not_found', 'Sala no encontrada');
    if (target.is_admin || target.user_id === room.created_by) throw new ApiError(403, 'forbidden', 'No puedes moderar a este usuario');
    const isOwner = room.created_by === conn.userId || member.identity.isAdmin;
    const cleanReason = String(reason ?? '').slice(0, 200);
    const mins = Math.max(1, Math.min(Number(minutes) || (action === 'kick' ? 10 : 5), 7 * 24 * 60));

    switch (action) {
      case 'kick':
      case 'mute': {
        await this.db.query(
          `INSERT INTO retro_sanctions (room_id, user_id, kind, until, reason, issued_by) VALUES ($1,$2,$3, now() + ($4::int * interval '1 minute'), $5, $6)`,
          [roomId, target.user_id, action, mins, cleanReason, conn.userId],
        );
        const until = new Date(Date.now() + mins * 60000).toISOString();
        for (const c of this.byUser.get(target.user_id) ?? []) {
          if (!c.rooms.has(roomId)) continue;
          this.send(c, { type: 'retro.sanction', roomId, kind: action, until, reason: cleanReason });
          if (action === 'kick') this.retroLeave(c, roomId);
        }
        await this.systemMessage(roomId, action === 'kick'
          ? `${target.nick} ha sido expulsado/a de la sala durante ${mins} min${cleanReason ? ` (${cleanReason})` : ''}`
          : `${target.nick} ha sido silenciado/a durante ${mins} min${cleanReason ? ` (${cleanReason})` : ''}`);
        break;
      }
      case 'unmute': {
        await this.db.query(`UPDATE retro_sanctions SET until=now() WHERE room_id=$1 AND user_id=$2 AND kind='mute' AND until > now()`, [roomId, target.user_id]);
        for (const c of this.byUser.get(target.user_id) ?? []) if (c.rooms.has(roomId)) this.send(c, { type: 'retro.sanction', roomId, kind: 'unmute', until: null, reason: '' });
        await this.systemMessage(roomId, `${target.nick} puede volver a hablar`);
        break;
      }
      case 'op':
      case 'deop': {
        if (!isOwner) throw new ApiError(403, 'forbidden', 'Solo el creador de la sala puede nombrar moderadores');
        if (action === 'op') await this.db.query('INSERT INTO retro_room_mods (room_id, user_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [roomId, target.user_id]);
        else await this.db.query('DELETE FROM retro_room_mods WHERE room_id=$1 AND user_id=$2', [roomId, target.user_id]);
        for (const m of this.rooms.get(roomId)?.values() ?? []) if (m.identity.userId === target.user_id) m.isMod = action === 'op';
        this.broadcastRoom(roomId, { type: 'retro.users', roomId, users: this.roomUsers(roomId) });
        await this.systemMessage(roomId, action === 'op' ? `${target.nick} ahora es moderador/a` : `${target.nick} ya no es moderador/a`);
        break;
      }
      default:
        throw new ApiError(400, 'bad_request', 'Acción desconocida');
    }
  }

  closeRetroRoom(roomId: string, reason: string) {
    const room = this.rooms.get(roomId);
    if (!room) return;
    for (const m of [...room.values()]) {
      this.send(m.conn, { type: 'retro.closed', roomId, reason });
      m.conn.rooms.delete(roomId);
    }
    this.rooms.delete(roomId);
  }
}
