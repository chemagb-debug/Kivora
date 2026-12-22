import { createHmac } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import { ApiError } from '../errors.js';
import { insertMessage } from '../messages.js';
import type { Conn } from './hub.js';

type Media = 'audio' | 'video';
type EndReason = 'hangup' | 'rejected' | 'missed' | 'cancelled' | 'busy' | 'disconnected' | 'failed';

interface Call {
  id: string;
  conversationId: string;
  media: Media;
  callerId: string;
  calleeId: string;
  callerConn: Conn;
  calleeConn: Conn | null;
  status: 'ringing' | 'active';
  answeredAt: number | null;
  timer: NodeJS.Timeout | null;
}

/**
 * Llamadas y videollamadas 1 a 1 con WebRTC. El servidor solo hace de señalización:
 * reenvía ofertas SDP y candidatos ICE entre los dos dispositivos. El audio y el vídeo viajan
 * directamente (o a través de un servidor TURN) cifrados con DTLS-SRTP, que es obligatorio en WebRTC.
 * No es cifrado de extremo a extremo verificable si el tráfico pasa por un TURN de terceros
 * sin verificación de huellas; ver docs/ARCHITECTURE.md.
 */
export class CallManager {
  private calls = new Map<string, Call>();
  private byUser = new Map<string, string>(); // userId -> callId (una llamada a la vez)

  constructor(private app: FastifyInstance) {}

  get turnConfigured() {
    const c = this.app.cfg.calls;
    return (c.turnUrls.length > 0 && !!c.turnSecret) || (!!c.cloudflareTurnKeyId && !!c.cloudflareTurnApiToken);
  }

  async iceServers(userId: string) {
    const c = this.app.cfg.calls;
    // 1) TURN de Cloudflare: credenciales temporales pedidas a su API (incluye sus propios STUN)
    if (c.cloudflareTurnKeyId && c.cloudflareTurnApiToken) {
      try {
        const res = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(c.cloudflareTurnKeyId)}/credentials/generate-ice-servers`, {
          method: 'POST',
          headers: { Authorization: `Bearer ${c.cloudflareTurnApiToken}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({ ttl: c.turnTtlSec }),
          signal: AbortSignal.timeout(5000),
        });
        if (res.ok) {
          const j: any = await res.json();
          if (Array.isArray(j.iceServers)) return { iceServers: j.iceServers, turn: true, provider: 'cloudflare', ttlSec: c.turnTtlSec };
        }
        this.app.log.warn({ status: res.status }, 'Cloudflare TURN no devolvió credenciales; se usa solo STUN');
      } catch (e) {
        this.app.log.warn({ err: e }, 'Cloudflare TURN no responde; se usa solo STUN');
      }
    }
    const servers: { urls: string[]; username?: string; credential?: string }[] = [];
    if (c.stunUrls.length) servers.push({ urls: c.stunUrls });
    // 2) coturn propio: credenciales del "TURN REST API" (use-auth-secret / static-auth-secret)
    if (c.turnUrls.length && c.turnSecret) {
      const username = `${Math.floor(Date.now() / 1000) + c.turnTtlSec}:${userId}`;
      const credential = createHmac('sha1', c.turnSecret).update(username).digest('base64');
      servers.push({ urls: c.turnUrls, username, credential });
      return { iceServers: servers, turn: true, provider: 'coturn', ttlSec: c.turnTtlSec };
    }
    return { iceServers: servers, turn: false, provider: 'none', ttlSec: c.turnTtlSec };
  }

  private publicCall(call: Call) {
    return { id: call.id, conversationId: call.conversationId, media: call.media, callerId: call.callerId, calleeId: call.calleeId, status: call.status };
  }

  async invite(conn: Conn, conversationId: string, media: Media) {
    const { db, hub, push } = this.app;
    if (media !== 'audio' && media !== 'video') throw new ApiError(400, 'bad_request', 'Tipo de llamada no válido');
    const r = await db.query(
      `SELECT c.kind, (SELECT user_id FROM conversation_members WHERE conversation_id=c.id AND user_id<>$2 LIMIT 1) AS other
       FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id AND m.user_id=$2 WHERE c.id=$1`,
      [conversationId, conn.userId],
    );
    const row = r.rows[0];
    if (!row) throw new ApiError(404, 'not_found', 'Conversación no encontrada');
    if (row.kind !== 'direct' || !row.other) throw new ApiError(400, 'group_calls_unavailable', 'Las llamadas de grupo llegarán más adelante');
    const blocked = await db.query(
      'SELECT 1 FROM blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1)', [conn.userId, row.other],
    );
    if (blocked.rowCount) throw new ApiError(403, 'forbidden', 'No puedes llamar a este usuario');
    if (this.byUser.has(conn.userId)) throw new ApiError(409, 'already_in_call', 'Ya estás en una llamada');

    const ins = await db.query(
      `INSERT INTO calls (conversation_id, caller_id, callee_id, media) VALUES ($1,$2,$3,$4) RETURNING id`,
      [conversationId, conn.userId, row.other, media],
    );
    const call: Call = {
      id: ins.rows[0].id, conversationId, media, callerId: conn.userId, calleeId: row.other,
      callerConn: conn, calleeConn: null, status: 'ringing', answeredAt: null, timer: null,
    };
    if (this.byUser.has(row.other)) {
      await db.query(`UPDATE calls SET status='busy', ended_at=now() WHERE id=$1`, [call.id]);
      hub.send(conn, { type: 'call.ended', callId: call.id, reason: 'busy' });
      await this.logMessage(call, 'busy', 0);
      return;
    }
    this.calls.set(call.id, call);
    this.byUser.set(call.callerId, call.id);
    this.byUser.set(call.calleeId, call.id);
    call.timer = setTimeout(() => { this.finish(call, 'missed').catch(() => {}); }, this.app.cfg.calls.ringTimeoutSec * 1000);

    hub.send(conn, { type: 'call.ringing', call: this.publicCall(call) });
    const caller = await db.query('SELECT display_name, avatar_color, kivora_id FROM users WHERE id=$1', [conn.userId]);
    const from = { id: conn.userId, displayName: caller.rows[0]?.display_name, avatarColor: caller.rows[0]?.avatar_color, kivoraId: caller.rows[0]?.kivora_id };
    if (hub.isOnline(call.calleeId)) {
      hub.sendToUser(call.calleeId, { type: 'call.incoming', call: this.publicCall(call), from });
    } else {
      push.sendToUser(call.calleeId,
        { type: 'call.incoming', callId: call.id, conversationId, media, callerId: conn.userId },
        { title: from.displayName ?? 'KIVORA', body: media === 'video' ? 'Videollamada entrante' : 'Llamada entrante', ttlSec: this.app.cfg.calls.ringTimeoutSec },
      ).catch(() => {});
    }
  }

  private get(callId: string, conn: Conn) {
    const call = this.calls.get(String(callId));
    if (!call || (conn.userId !== call.callerId && conn.userId !== call.calleeId)) {
      throw new ApiError(404, 'call_not_found', 'La llamada ya no existe');
    }
    return call;
  }

  async accept(conn: Conn, callId: string) {
    const call = this.get(callId, conn);
    if (conn.userId !== call.calleeId || call.status !== 'ringing') throw new ApiError(409, 'bad_state', 'No se puede aceptar');
    if (call.timer) clearTimeout(call.timer);
    call.timer = null;
    call.status = 'active';
    call.calleeConn = conn;
    call.answeredAt = Date.now();
    await this.app.db.query(`UPDATE calls SET status='active', answered_at=now() WHERE id=$1`, [call.id]);
    this.app.hub.send(call.callerConn, { type: 'call.accepted', call: this.publicCall(call) });
    // Los demás dispositivos del destinatario dejan de sonar
    for (const c of this.app.hub.connsOf(call.calleeId)) {
      if (c !== conn) this.app.hub.send(c, { type: 'call.ended', callId: call.id, reason: 'answered_elsewhere' });
    }
  }

  async reject(conn: Conn, callId: string) {
    const call = this.get(callId, conn);
    if (conn.userId !== call.calleeId || call.status !== 'ringing') throw new ApiError(409, 'bad_state', 'No se puede rechazar');
    await this.finish(call, 'rejected');
  }

  async end(conn: Conn, callId: string) {
    const call = this.get(callId, conn);
    if (call.status === 'ringing') {
      await this.finish(call, conn.userId === call.callerId ? 'cancelled' : 'rejected');
    } else {
      await this.finish(call, 'hangup');
    }
  }

  /** Reenvía SDP/ICE al otro extremo. */
  signal(conn: Conn, callId: string, data: unknown) {
    const call = this.get(callId, conn);
    if (data === null || typeof data !== 'object') throw new ApiError(400, 'bad_request', 'Señal no válida');
    const target = conn.userId === call.callerId ? call.calleeConn : call.callerConn;
    if (conn.userId === call.calleeId && conn !== call.calleeConn) throw new ApiError(409, 'bad_state', 'Otro dispositivo atendió la llamada');
    if (!target) throw new ApiError(409, 'bad_state', 'La llamada aún no se ha aceptado');
    this.app.hub.send(target, { type: 'call.signal', callId: call.id, data });
  }

  /** Si se cae la conexión de uno de los extremos, se cuelga. */
  onDisconnect(conn: Conn) {
    const callId = this.byUser.get(conn.userId);
    if (!callId) return;
    const call = this.calls.get(callId);
    if (!call) return;
    if (call.callerConn === conn || call.calleeConn === conn) this.finish(call, 'disconnected').catch(() => {});
  }

  private async finish(call: Call, reason: EndReason) {
    if (!this.calls.has(call.id)) return;
    this.calls.delete(call.id);
    if (this.byUser.get(call.callerId) === call.id) this.byUser.delete(call.callerId);
    if (this.byUser.get(call.calleeId) === call.id) this.byUser.delete(call.calleeId);
    if (call.timer) clearTimeout(call.timer);
    const durationSec = call.answeredAt ? Math.round((Date.now() - call.answeredAt) / 1000) : 0;
    const status = call.answeredAt ? 'ended' : reason === 'rejected' ? 'rejected' : reason === 'disconnected' ? 'failed' : 'missed';
    await this.app.db.query('UPDATE calls SET status=$2, ended_at=now() WHERE id=$1', [call.id, status]);
    const ev = { type: 'call.ended', callId: call.id, reason, durationSec };
    this.app.hub.sendToUser(call.callerId, ev);
    this.app.hub.sendToUser(call.calleeId, ev);
    await this.logMessage(call, status, durationSec);
  }

  private async logMessage(call: { id: string; conversationId: string; media: Media; callerId: string }, status: string, durationSec: number) {
    const what = call.media === 'video' ? 'Videollamada' : 'Llamada de voz';
    const mm = Math.floor(durationSec / 60), ss = String(durationSec % 60).padStart(2, '0');
    const body = status === 'ended' ? `${what} · ${mm}:${ss}`
      : status === 'rejected' ? `${what} rechazada`
      : status === 'busy' ? `${what} · ocupado`
      : status === 'failed' ? `${what} interrumpida`
      : `${what} perdida`;
    await insertMessage(this.app, call.conversationId, call.callerId, body, {
      kind: 'call', meta: { callId: call.id, media: call.media, status, durationSec },
    });
  }
}
