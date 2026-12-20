import type { FastifyInstance } from 'fastify';
import type { WebSocket } from 'ws';
import { verifyAccess } from '../auth.js';
import { ApiError } from '../errors.js';
import type { Conn } from './hub.js';

/**
 * Protocolo WebSocket (JSON). El primer mensaje debe ser {type:"auth", token}.
 * Cliente → servidor: ping, typing, retro.join, retro.leave, retro.say, retro.mod,
 *   call.invite, call.accept, call.reject, call.end, call.signal
 * Servidor → cliente: ready, pong, error, chat.*, retro.*, world.*, age.*,
 *   call.ringing, call.incoming, call.accepted, call.signal, call.ended
 */
export async function registerWebSocket(app: FastifyInstance) {
  const { hub, db, cfg } = app;

  app.get('/ws', { websocket: true }, (socket: WebSocket, req) => {
    let conn: Conn | null = null;
    let alive = true;
    const authTimer = setTimeout(() => { if (!conn) socket.close(4000, 'auth_timeout'); }, 10000);
    const heartbeat = setInterval(() => {
      if (!alive) return socket.terminate();
      alive = false;
      socket.ping();
    }, 30000);
    socket.on('pong', () => { alive = true; });

    const sendError = (e: unknown, ref?: unknown) => {
      const err = e instanceof ApiError ? e : null;
      if (!err) req.log.error(e);
      socket.send(JSON.stringify({ type: 'error', code: err?.code ?? 'internal', message: err?.message ?? 'Error interno', ref }));
    };

    socket.on('message', async (raw) => {
      let msg: any;
      try {
        msg = JSON.parse(raw.toString());
      } catch {
        return sendError(new ApiError(400, 'bad_json', 'JSON inválido'));
      }
      try {
        if (!conn) {
          if (msg.type !== 'auth' || typeof msg.token !== 'string') throw new ApiError(401, 'unauthorized', 'Autentícate primero');
          const user = verifyAccess(cfg, msg.token);
          const s = await db.query('SELECT 1 FROM sessions WHERE id=$1 AND revoked_at IS NULL AND expires_at > now()', [user.sid]);
          if (!s.rowCount) throw new ApiError(401, 'session_revoked', 'Sesión cerrada');
          clearTimeout(authTimer);
          conn = hub.add(socket, user.id, user.sid);
          socket.send(JSON.stringify({ type: 'ready', userId: user.id }));
          return;
        }
        switch (msg.type) {
          case 'ping':
            socket.send(JSON.stringify({ type: 'pong', t: msg.t ?? null }));
            break;
          case 'typing': {
            if (typeof msg.conversationId !== 'string') break;
            const r = await db.query('SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2', [msg.conversationId, conn.userId]).catch(() => ({ rowCount: 0 }));
            if (!r.rowCount) break;
            const members = await db.query('SELECT user_id FROM conversation_members WHERE conversation_id=$1 AND user_id<>$2', [msg.conversationId, conn.userId]);
            for (const m of members.rows) hub.sendToUser(m.user_id, { type: 'chat.typing', conversationId: msg.conversationId, userId: conn.userId });
            break;
          }
          case 'retro.join':
            await hub.retroJoin(conn, String(msg.roomId), { password: msg.password, inviteCode: msg.inviteCode });
            break;
          case 'retro.leave':
            hub.retroLeave(conn, String(msg.roomId));
            break;
          case 'retro.say':
            await hub.retroSay(conn, String(msg.roomId), msg.body, msg.replyToId ? String(msg.replyToId) : undefined);
            break;
          case 'retro.mod':
            await hub.retroMod(conn, String(msg.roomId), String(msg.action), String(msg.targetUid), msg.minutes, msg.reason);
            break;
          case 'call.invite':
            await app.calls.invite(conn, String(msg.conversationId), msg.media);
            break;
          case 'call.accept':
            await app.calls.accept(conn, String(msg.callId));
            break;
          case 'call.reject':
            await app.calls.reject(conn, String(msg.callId));
            break;
          case 'call.end':
            await app.calls.end(conn, String(msg.callId));
            break;
          case 'call.signal':
            app.calls.signal(conn, String(msg.callId), msg.data);
            break;
          default:
            throw new ApiError(400, 'unknown_type', 'Tipo de mensaje desconocido');
        }
      } catch (e: any) {
        // uuid mal formado en consultas → error de cliente
        if (e?.code === '22P02') e = new ApiError(400, 'bad_request', 'Identificador no válido');
        sendError(e, msg?.ref ?? msg?.type);
        if (!conn) socket.close(4001, 'unauthorized');
      }
    });

    socket.on('close', () => {
      clearTimeout(authTimer);
      clearInterval(heartbeat);
      if (conn) hub.remove(conn);
    });
  });
}
