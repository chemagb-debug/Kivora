import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { startServer } from './helpers.js';

let s: Awaited<ReturnType<typeof startServer>>;
beforeAll(async () => { s = await startServer(); });
afterAll(async () => { await s?.stop(); });

async function retroUser(nick: string, color = '#00E5FF') {
  const u = await s.register();
  const v = await s.api('POST', '/v1/age-verification/start', u.accessToken);
  expect(v.body.status).toBe('approved');
  const p = await s.api('PUT', '/v1/retro/me', u.accessToken, { nick, color });
  expect(p.status).toBe(200);
  return { ...u, uid: p.body.profile.uid as string };
}

describe('RETRO', () => {
  it('tiene las 18 salas oficiales', async () => {
    const u = await s.register();
    const r = await s.api('GET', '/v1/retro/rooms', u.accessToken);
    const names = r.body.rooms.filter((x: any) => x.isOfficial).map((x: any) => x.name);
    expect(names.length).toBe(18);
    expect(names).toContain('La Cafetería');
    expect(names).toContain('Noches sin dormir');
    expect(names).toContain('Amistades');
  });

  it('bloquea a menores y a adultos sin verificar', async () => {
    const y = new Date().getUTCFullYear() - 16;
    const teen = await s.register({ birthDate: `${y}-01-01` });
    expect((await s.api('POST', '/v1/age-verification/start', teen.accessToken)).status).toBe(403);
    expect((await s.api('PUT', '/v1/retro/me', teen.accessToken, { nick: 'teen', color: '#FFFFFF' })).status).toBe(403);

    const adult = await s.register();
    const put = await s.api('PUT', '/v1/retro/me', adult.accessToken, { nick: 'sinverificar', color: '#FFFFFF' });
    expect(put.status).toBe(403);
    expect(put.body.error.code).toBe('age_verification_required');

    const me = await s.api('GET', '/v1/retro/me', adult.accessToken);
    expect(me.body.eligible).toBe(false);

    const rooms = await s.api('GET', '/v1/retro/rooms', adult.accessToken);
    const ws = await s.ws(adult.accessToken);
    ws.send({ type: 'retro.join', roomId: rooms.body.rooms[0].id });
    const err = await ws.wait((e) => e.type === 'error');
    expect(err.code).toBe('age_verification_required');
    ws.close();
  });

  it('nicks únicos y anonimato frente a otros usuarios', async () => {
    const a = await retroUser('Neo');
    const b = await s.register();
    await s.api('POST', '/v1/age-verification/start', b.accessToken);
    const dup = await s.api('PUT', '/v1/retro/me', b.accessToken, { nick: 'neo', color: '#FFFFFF' });
    expect(dup.status).toBe(409);
    expect(a.uid).not.toContain(a.user.id);
  });

  it('chat en tiempo real, presencia, moderación, bloqueo y denuncias', async () => {
    const owner = await retroUser('Morfeo', '#FF4FD8');
    const pepe = await retroUser('Pepe_90', '#FFE14F');
    const troll = await retroUser('Troll', '#FF5252');

    const created = await s.api('POST', '/v1/retro/rooms', owner.accessToken, {
      name: 'Los del 99', description: 'Nostalgia pura', category: 'musica', language: 'es', capacity: 10, rules: 'Buen rollo', durationHours: 24,
    });
    expect(created.status).toBe(201);
    const room = created.body.room;
    expect(room.isOwner).toBe(true);
    expect(room.expiresAt).toBeTruthy();

    const list = await s.api('GET', '/v1/retro/rooms?q=del%2099', pepe.accessToken);
    expect(list.body.rooms.map((r: any) => r.id)).toContain(room.id);
    expect(list.body.rooms[0].inviteCode).toBeUndefined();

    const wo = await s.ws(owner.accessToken);
    const wp = await s.ws(pepe.accessToken);
    const wt = await s.ws(troll.accessToken);

    wo.send({ type: 'retro.join', roomId: room.id });
    const joined = await wo.wait((e) => e.type === 'retro.joined');
    expect(joined.you.isMod).toBe(true);
    expect(joined.roomId).toBe(room.id);
    expect(joined.you.nick).toBe('Morfeo');

    wp.send({ type: 'retro.join', roomId: room.id });
    await wp.wait((e) => e.type === 'retro.joined');
    const pres = await wo.wait((e) => e.type === 'retro.presence' && e.action === 'join' && e.user.nick === 'Pepe_90');
    expect(pres.user.nick).toBe('Pepe_90');
    expect(JSON.stringify(pres)).not.toContain(pepe.user.id);
    expect(JSON.stringify(pres)).not.toContain(pepe.user.email);

    wt.send({ type: 'retro.join', roomId: room.id });
    const tj = await wt.wait((e) => e.type === 'retro.joined');
    expect(tj.users.length).toBe(3);

    wp.send({ type: 'retro.say', roomId: room.id, body: 'Hola a todos :)' });
    const m1 = await wo.wait((e) => e.type === 'retro.message' && e.message.body === 'Hola a todos :)');
    expect(m1.message.nick).toBe('Pepe_90');
    expect(m1.message.color).toBe('#FFE14F');

    wo.send({ type: 'retro.say', roomId: room.id, body: '/me sirve unos cafés', replyToId: m1.message.id });
    const act = await wp.wait((e) => e.type === 'retro.message' && e.message.kind === 'action');
    expect(act.message.body).toBe('sirve unos cafés');
    expect(act.message.replyTo.nick).toBe('Pepe_90');

    // Pepe bloquea a Troll: deja de recibir sus mensajes
    await s.api('POST', '/v1/retro/blocks', pepe.accessToken, { uid: troll.uid });
    wt.send({ type: 'retro.say', roomId: room.id, body: 'spam spam' });
    const spam = await wo.wait((e) => e.type === 'retro.message' && e.message.body === 'spam spam');
    await new Promise((r) => setTimeout(r, 200));
    expect(wp.events.some((e) => e.type === 'retro.message' && e.message.body === 'spam spam')).toBe(false);

    // Denuncia con copia del mensaje
    const rep = await s.api('POST', '/v1/retro/reports', pepe.accessToken, { roomId: room.id, messageId: spam.message.id, reason: 'spam' });
    expect(rep.status).toBe(201);

    // Control anti-flood
    for (let i = 0; i < 6; i++) wt.send({ type: 'retro.say', roomId: room.id, body: `flood ${i}` });
    const flood = await wt.wait((e) => e.type === 'error' && e.code === 'flood');
    expect(flood).toBeTruthy();

    // Un usuario normal no puede moderar
    wp.send({ type: 'retro.mod', roomId: room.id, action: 'kick', targetUid: troll.uid });
    expect((await wp.wait((e) => e.type === 'error' && e.code !== 'flood')).code).toBe('forbidden');

    // Silenciar
    wo.send({ type: 'retro.mod', roomId: room.id, action: 'mute', targetUid: troll.uid, minutes: 5, reason: 'spam' });
    await wt.wait((e) => e.type === 'retro.sanction' && e.kind === 'mute');
    wt.send({ type: 'retro.say', roomId: room.id, body: 'sigo aquí' });
    expect((await wt.wait((e) => e.type === 'error' && e.code === 'muted')).code).toBe('muted');

    // Expulsión temporal: sale de la sala y no puede volver
    wo.send({ type: 'retro.mod', roomId: room.id, action: 'kick', targetUid: troll.uid, minutes: 10 });
    await wt.wait((e) => e.type === 'retro.sanction' && e.kind === 'kick');
    await wo.wait((e) => e.type === 'retro.presence' && e.action === 'leave' && e.user.nick === 'Troll');
    wt.send({ type: 'retro.join', roomId: room.id });
    expect((await wt.wait((e) => e.type === 'error' && e.code !== 'flood')).code).toBe('kicked');

    // Nombrar moderador
    wo.send({ type: 'retro.mod', roomId: room.id, action: 'op', targetUid: pepe.uid });
    const users = await wp.wait((e) => e.type === 'retro.users');
    expect(users.users.find((u: any) => u.nick === 'Pepe_90').isMod).toBe(true);

    // Historial
    const hist = await s.api('GET', `/v1/retro/rooms/${room.id}/messages`, pepe.accessToken);
    expect(hist.body.messages.length).toBeGreaterThan(2);
    expect(hist.body.messages.some((m: any) => m.body === 'spam spam')).toBe(true);

    // Admin ve la denuncia
    const admin = await s.register({ email: 'admin@kivora.test' });
    const reports = await s.api('GET', '/v1/admin/reports', admin.accessToken);
    expect(reports.body.reports[0].messageSnapshot).toBe('<Troll> spam spam');
    expect((await s.api('GET', '/v1/admin/reports', pepe.accessToken)).status).toBe(403);

    wo.close(); wp.close(); wt.close();
  });

  it('salas privadas con invitación y contraseña, y aforo', async () => {
    const owner = await retroUser('Trinity');
    const guest = await retroUser('Invitado');
    const r = await s.api('POST', '/v1/retro/rooms', owner.accessToken, { name: 'Secreta', isPrivate: true, password: 'clave123', capacity: 2 });
    const room = r.body.room;
    expect(room.inviteCode).toBeTruthy();
    expect(room.hasPassword).toBe(true);

    const pub = await s.api('GET', '/v1/retro/rooms', guest.accessToken);
    expect(pub.body.rooms.map((x: any) => x.id)).not.toContain(room.id);
    expect((await s.api('GET', `/v1/retro/rooms/${room.id}`, guest.accessToken)).status).toBe(404);

    const byInvite = await s.api('POST', '/v1/retro/rooms/join-by-invite', guest.accessToken, { code: room.inviteCode });
    expect(byInvite.body.room.id).toBe(room.id);
    expect(byInvite.body.room.inviteCode).toBeUndefined();

    const wg = await s.ws(guest.accessToken);
    wg.send({ type: 'retro.join', roomId: room.id });
    expect((await wg.wait((e) => e.type === 'error')).code).toBe('invite_required');
    wg.send({ type: 'retro.join', roomId: room.id, password: 'clave123' });
    await wg.wait((e) => e.type === 'retro.joined');

    const third = await retroUser('Tercero');
    const w3 = await s.ws(third.accessToken);
    w3.send({ type: 'retro.join', roomId: room.id, inviteCode: room.inviteCode });
    await w3.wait((e) => e.type === 'retro.joined');
    // Aforo 2 completo (Invitado + Tercero)
    const fourth = await retroUser('Cuarto');
    const w4 = await s.ws(fourth.accessToken);
    w4.send({ type: 'retro.join', roomId: room.id, inviteCode: room.inviteCode });
    expect((await w4.wait((e) => e.type === 'error')).code).toBe('room_full');
    wg.close(); w3.close(); w4.close();
  });

  it('verificación por administrador', async () => {
    await s.stop();
    s = await startServer({ AGE_VERIFICATION_PROVIDER: 'admin' });
    const admin = await s.register({ email: 'admin@kivora.test' });
    const u = await s.register();
    expect((await s.api('POST', '/v1/age-verification/start', u.accessToken)).body.status).toBe('pending');
    expect((await s.api('POST', '/v1/age-verification/start', u.accessToken)).status).toBe(409);
    const pending = await s.api('GET', '/v1/admin/age-verification', admin.accessToken);
    expect(pending.body.requests.length).toBe(1);
    await s.api('POST', `/v1/admin/age-verification/${pending.body.requests[0].id}/decide`, admin.accessToken, { approve: true });
    expect((await s.api('GET', '/v1/retro/me', u.accessToken)).body.eligible).toBe(true);
  });

  it('el modo dev de verificación no arranca en producción', async () => {
    const { loadConfig } = await import('../src/config.js');
    const prev = { ...process.env };
    Object.assign(process.env, { NODE_ENV: 'production', AGE_VERIFICATION_PROVIDER: 'dev' });
    expect(() => loadConfig()).toThrow();
    process.env = prev;
  });
});
