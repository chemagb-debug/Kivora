import jwt from 'jsonwebtoken';
import { createHash, randomBytes, createHmac } from 'node:crypto';
import { hash, verify } from '@node-rs/argon2';
import type { FastifyRequest } from 'fastify';
import type { Config } from './config.js';
import { ApiError } from './errors.js';

export interface AuthUser { id: string; sid: string }

export const hashPassword = (p: string) => hash(p, { memoryCost: 19456, timeCost: 2, parallelism: 1 });
export const verifyPassword = (h: string, p: string) => verify(h, p).catch(() => false);

export const newRefreshToken = () => randomBytes(32).toString('base64url');
export const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');

export function signAccess(cfg: Config, userId: string, sessionId: string) {
  return jwt.sign({ sid: sessionId }, cfg.jwtSecret, { subject: userId, expiresIn: cfg.accessTokenTtlSec, issuer: 'kivora' });
}

export function verifyAccess(cfg: Config, token: string): AuthUser {
  try {
    const p = jwt.verify(token, cfg.jwtSecret, { issuer: 'kivora' }) as jwt.JwtPayload;
    if (!p.sub || typeof p.sid !== 'string') throw new Error('token inválido');
    return { id: p.sub, sid: p.sid };
  } catch {
    throw new ApiError(401, 'unauthorized', 'Sesión no válida o caducada');
  }
}

export function bearer(req: FastifyRequest): string | undefined {
  const h = req.headers.authorization;
  if (h?.startsWith('Bearer ')) return h.slice(7);
  return undefined;
}

/** Identificador opaco y estable para RETRO: permite bloquear/moderar sin revelar la cuenta. */
export function anonId(cfg: Config, userId: string) {
  return createHmac('sha256', cfg.anonSecret).update(userId).digest('base64url').slice(0, 12);
}

export function ageFromBirthDate(birth: Date | string, now = new Date()): number {
  const b = typeof birth === 'string' ? new Date(birth + (birth.length === 10 ? 'T00:00:00Z' : '')) : birth;
  let age = now.getUTCFullYear() - b.getUTCFullYear();
  const m = now.getUTCMonth() - b.getUTCMonth();
  if (m < 0 || (m === 0 && now.getUTCDate() < b.getUTCDate())) age--;
  return age;
}
