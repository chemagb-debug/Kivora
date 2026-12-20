import jwt from 'jsonwebtoken';
import type { FastifyBaseLogger } from 'fastify';
import type { Config } from './config.js';
import type { Db } from './db.js';
import type { Hub } from './realtime/hub.js';
import { previewText } from './messages.js';

interface ServiceAccount { project_id: string; client_email: string; private_key: string; token_uri?: string }

/**
 * Notificaciones push con Firebase Cloud Messaging (API HTTP v1).
 * Requiere FCM_SERVICE_ACCOUNT_JSON (cuenta de servicio de un proyecto Firebase propio).
 * Sin esa variable el servicio queda desactivado: no se simula ningún envío.
 * Privacidad: por defecto la notificación NO incluye el texto del mensaje, solo quién escribe.
 */
export class Push {
  private sa: ServiceAccount | null = null;
  private token: { value: string; exp: number } | null = null;

  constructor(cfg: Config, private db: Db, private hub: Hub, private log: FastifyBaseLogger) {
    const raw = cfg.push.fcmServiceAccountJson.trim();
    if (raw) {
      try {
        const json = raw.startsWith('{') ? raw : Buffer.from(raw, 'base64').toString('utf8');
        const sa = JSON.parse(json);
        if (!sa.project_id || !sa.client_email || !sa.private_key) throw new Error('faltan campos');
        this.sa = sa;
      } catch (e) {
        throw new Error('FCM_SERVICE_ACCOUNT_JSON no es una cuenta de servicio válida');
      }
    }
  }

  get enabled() { return this.sa !== null; }

  private async accessToken(): Promise<string> {
    const sa = this.sa!;
    const now = Math.floor(Date.now() / 1000);
    if (this.token && this.token.exp - 60 > now) return this.token.value;
    const tokenUri = sa.token_uri ?? 'https://oauth2.googleapis.com/token';
    const assertion = jwt.sign(
      { iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: tokenUri, iat: now, exp: now + 3600 },
      sa.private_key, { algorithm: 'RS256' },
    );
    const res = await fetch(tokenUri, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
    });
    if (!res.ok) throw new Error(`OAuth de Google respondió ${res.status}`);
    const j: any = await res.json();
    this.token = { value: j.access_token, exp: now + Number(j.expires_in ?? 3600) };
    return this.token.value;
  }

  /** Envía un mensaje de datos a todos los dispositivos de un usuario. */
  async sendToUser(userId: string, data: Record<string, string>, opts: { title?: string; body?: string; ttlSec?: number; collapseKey?: string } = {}) {
    if (!this.sa) return 0;
    const r = await this.db.query('SELECT token FROM push_tokens WHERE user_id=$1', [userId]);
    if (!r.rowCount) return 0;
    const access = await this.accessToken();
    let sent = 0;
    for (const { token } of r.rows) {
      const res = await fetch(`https://fcm.googleapis.com/v1/projects/${this.sa.project_id}/messages:send`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: {
            token,
            data: { ...data, ...(opts.title ? { title: opts.title } : {}), ...(opts.body ? { body: opts.body } : {}) },
            android: { priority: 'high', ttl: `${opts.ttlSec ?? 3600}s`, ...(opts.collapseKey ? { collapse_key: opts.collapseKey } : {}) },
          },
        }),
      });
      if (res.ok) { sent++; continue; }
      const txt = await res.text();
      if (res.status === 404 || res.status === 400 && txt.includes('INVALID_ARGUMENT') && txt.includes('registration')) {
        await this.db.query('DELETE FROM push_tokens WHERE token=$1', [token]);
      } else {
        this.log.warn({ status: res.status }, 'FCM rechazó el envío');
      }
    }
    return sent;
  }

  /** Avisa de un mensaje nuevo a los miembros que no están conectados. */
  async notifyMessage(convId: string, msg: { id: string; senderId: string | null; kind: string; body: string }) {
    if (!this.sa) return;
    const r = await this.db.query(
      `SELECT m.user_id, u.notify_previews, s.display_name AS sender_name, c.kind AS conv_kind, c.title
       FROM conversation_members m
       JOIN users u ON u.id=m.user_id
       JOIN conversations c ON c.id=m.conversation_id
       LEFT JOIN users s ON s.id=$2
       WHERE m.conversation_id=$1 AND m.user_id IS DISTINCT FROM $2`,
      [convId, msg.senderId],
    );
    for (const row of r.rows) {
      if (this.hub.isOnline(row.user_id)) continue;
      const title = row.conv_kind === 'group' ? `${row.sender_name ?? 'KIVORA'} · ${row.title}` : (row.sender_name ?? 'KIVORA');
      const body = row.notify_previews ? previewText(msg.kind, msg.body).slice(0, 200) : 'Nuevo mensaje';
      await this.sendToUser(row.user_id, { type: 'chat.message', conversationId: convId, messageId: msg.id }, { title, body, collapseKey: convId });
    }
  }
}
