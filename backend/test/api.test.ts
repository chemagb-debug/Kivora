import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { startServer } from './helpers.js';

let s: Awaited<ReturnType<typeof startServer>>;
beforeAll(async () => { s = await startServer(); });
afterAll(async () => { await s?.stop(); });

describe('autenticación', () => {
  it('registra, inicia sesión, refresca y cierra sesión', async () => {
    const reg = await s.register({ email: 'ana@kivora.test', kivoraId: 'ana' });
    expect(reg.user.kivoraId).toBe('ana');
    expect(reg.user).not.toHaveProperty('passwordHash');

    const dup = await s.api('POST', '/v1/auth/register', undefined, { email: 'ana@kivora.test', password: '12345678', displayName: 'X', kivoraId: 'otra', birthDate: '1990-01-01' });
    expect(dup.status).toBe(409);

    const bad = await s.api('POST', '/v1/auth/login', undefined, { email: 'ana@kivora.test', password: 'mala' });
    expect(bad.status).toBe(401);

    const login = await s.api('POST', '/v1/auth/login', undefined, { email: 'ana', password: 'contraseña-segura-1', deviceName: 'Pixel' });
    expect(login.status).toBe(200);

    const me = await s.api('GET', '/v1/me', login.body.accessToken);
    expect(me.body.user.email).toBe('ana@kivora.test');

    const ref = await s.api('POST', '/v1/auth/refresh', undefined, { refreshToken: login.body.refreshToken });
    expect(ref.status).toBe(200);
    // El refresh token antiguo queda invalidado (rotación)
    const reuse = await s.api('POST', '/v1/auth/refresh', undefined, { refreshToken: login.body.refreshToken });
    expect(reuse.status).toBe(401);

    const sessions = await s.api('GET', '/v1/me/sessions', ref.body.accessToken);
    expect(sessions.body.sessions.length).toBe(2);

    // Revocar el primer dispositivo invalida su token al instante
    await s.api('DELETE', `/v1/me/sessions/${reg.refreshToken ? (sessions.body.sessions.find((x: any) => !x.current).id) : ''}`, ref.body.accessToken);
    const revoked = await s.api('GET', '/v1/me', reg.accessToken);
    expect(revoked.status).toBe(401);

    await s.api('POST', '/v1/auth/logout', ref.body.accessToken);
    expect((await s.api('GET', '/v1/me', ref.body.accessToken)).status).toBe(401);
  });

  it('rechaza menores de la edad mínima de registro', async () => {
    const y = new Date().getUTCFullYear() - 10;
    const r = await s.api('POST', '/v1/auth/register', undefined, { email: 'nino@kivora.test', password: '12345678', displayName: 'N', kivoraId: 'nino', birthDate: `${y}-01-01` });
    expect(r.status).toBe(403);
    expect(r.body.error.code).toBe('too_young');
  });

  it('valida datos y no expone datos privados en perfiles públicos', async () => {
    const r = await s.api('POST', '/v1/auth/register', undefined, { email: 'no-email', password: '1', displayName: '', kivoraId: 'a', birthDate: 'x' });
    expect(r.status).toBe(400);
    const a = await s.register();
    const b = await s.register({ kivoraId: 'publico_b' });
    const p = await s.api('GET', '/v1/users/publico_b', a.accessToken);
    expect(p.status).toBe(200);
    expect(p.body.profile).not.toHaveProperty('email');
    expect(p.body.profile).not.toHaveProperty('birthDate');
    expect(JSON.stringify(p.body)).not.toContain(b.user.email);
  });

  it('exporta y elimina la cuenta', async () => {
    const a = await s.register();
    const exp = await s.api('GET', '/v1/me/export', a.accessToken);
    expect(exp.body.account.kivoraId).toBe(a.user.kivoraId);
    expect((await s.api('DELETE', '/v1/me', a.accessToken, { password: 'mala' })).status).toBe(401);
    expect((await s.api('DELETE', '/v1/me', a.accessToken, { password: 'contraseña-segura-1' })).status).toBe(200);
    expect((await s.api('POST', '/v1/auth/login', undefined, { email: a.user.email, password: 'contraseña-segura-1' })).status).toBe(401);
  });
});

describe('PRIVATE: contactos, chats y grupos', () => {
  it('flujo completo de mensajería en tiempo real', async () => {
    const a = await s.register({ displayName: 'Alicia' });
    const b = await s.register({ displayName: 'Bruno' });
    const c = await s.register({ displayName: 'Carla' });

    // No se puede abrir chat sin tener al otro como contacto
    expect((await s.api('POST', '/v1/conversations/direct', a.accessToken, { userId: b.user.id })).status).toBe(403);

    const add = await s.api('POST', '/v1/contacts', a.accessToken, { kivoraId: '@' + b.user.kivoraId });
    expect(add.status).toBe(201);
    const contacts = await s.api('GET', '/v1/contacts', a.accessToken);
    expect(contacts.body.contacts.map((x: any) => x.id)).toEqual([b.user.id]);

    const conv = await s.api('POST', '/v1/conversations/direct', a.accessToken, { userId: b.user.id });
    expect(conv.status).toBe(200);
    const convId = conv.body.conversation.id;
    // idempotente
    expect((await s.api('POST', '/v1/conversations/direct', a.accessToken, { userId: b.user.id })).body.conversation.id).toBe(convId);

    const wsB = await s.ws(b.accessToken);
    const sent = await s.api('POST', `/v1/conversations/${convId}/messages`, a.accessToken, { body: 'Hola Bruno 👋' });
    expect(sent.status).toBe(201);
    const ev = await wsB.wait((e) => e.type === 'chat.message');
    expect(ev.message.body).toBe('Hola Bruno 👋');

    // B ve 1 no leído; tras marcar leído, 0
    let list = await s.api('GET', '/v1/conversations', b.accessToken);
    expect(list.body.conversations[0].unread).toBe(1);
    await s.api('POST', `/v1/conversations/${convId}/read`, b.accessToken);
    list = await s.api('GET', '/v1/conversations', b.accessToken);
    expect(list.body.conversations[0].unread).toBe(0);

    // Respuesta, edición y borrado
    const reply = await s.api('POST', `/v1/conversations/${convId}/messages`, b.accessToken, { body: '¡Hola!', replyToId: sent.body.message.id });
    expect(reply.body.message.replyTo.body).toBe('Hola Bruno 👋');
    expect((await s.api('PATCH', `/v1/messages/${reply.body.message.id}`, a.accessToken, { body: 'hack' })).status).toBe(403);
    const edited = await s.api('PATCH', `/v1/messages/${sent.body.message.id}`, a.accessToken, { body: 'Hola Bruno (editado)' });
    expect(edited.body.message.editedAt).toBeTruthy();
    const upd = await wsB.wait((e) => e.type === 'chat.message.updated');
    expect(upd.message.body).toBe('Hola Bruno (editado)');
    const del = await s.api('DELETE', `/v1/messages/${sent.body.message.id}`, a.accessToken);
    expect(del.body.message.deleted).toBe(true);
    expect(del.body.message.body).toBe('');

    const page = await s.api('GET', `/v1/conversations/${convId}/messages?limit=10`, b.accessToken);
    expect(page.body.messages.length).toBe(2);

    // Un tercero no puede leer la conversación
    expect((await s.api('GET', `/v1/conversations/${convId}/messages`, c.accessToken)).status).toBe(404);

    // Bloqueo: B bloquea a A, A ya no puede escribir
    await s.api('POST', '/v1/blocks', b.accessToken, { userId: a.user.id });
    expect((await s.api('POST', `/v1/conversations/${convId}/messages`, a.accessToken, { body: 'hola?' })).status).toBe(403);
    await s.api('DELETE', `/v1/blocks/${a.user.id}`, b.accessToken);

    // Grupos
    expect((await s.api('POST', '/v1/conversations/group', a.accessToken, { title: 'Equipo', memberIds: [c.user.id] })).status).toBe(400);
    await s.api('POST', '/v1/contacts', a.accessToken, { kivoraId: c.user.kivoraId });
    const g = await s.api('POST', '/v1/conversations/group', a.accessToken, { title: 'Equipo', memberIds: [b.user.id, c.user.id] });
    expect(g.status).toBe(201);
    expect(g.body.conversation.members.length).toBe(3);
    const gid = g.body.conversation.id;
    const sys = await wsB.wait((e) => e.type === 'chat.message' && e.conversationId === gid);
    expect(sys.message.kind).toBe('system');

    expect((await s.api('PATCH', `/v1/conversations/${gid}`, b.accessToken, { title: 'Mío' })).status).toBe(403);
    expect((await s.api('PATCH', `/v1/conversations/${gid}`, a.accessToken, { title: 'Equipo KIVORA' })).body.conversation.title).toBe('Equipo KIVORA');
    await s.api('POST', `/v1/conversations/${gid}/messages`, c.accessToken, { body: 'Hola grupo' });
    await wsB.wait((e) => e.type === 'chat.message' && e.message.body === 'Hola grupo');

    // Carla sale; el propietario se marcha y otro hereda la propiedad
    expect((await s.api('DELETE', `/v1/conversations/${gid}/members/${c.user.id}`, c.accessToken)).status).toBe(200);
    expect((await s.api('DELETE', `/v1/conversations/${gid}/members/${a.user.id}`, a.accessToken)).status).toBe(200);
    const after = await s.api('GET', `/v1/conversations/${gid}`, b.accessToken);
    expect(after.body.conversation.myRole).toBe('owner');
    wsB.close();
  });
});

describe('WORLD: perfiles públicos y seguidores', () => {
  it('busca, sigue y descubre perfiles sin depender del número de seguidores', async () => {
    const a = await s.register({ displayName: 'Creadora Nueva', kivoraId: 'creadora_nueva' });
    const b = await s.register({ displayName: 'Espectador' });
    await s.api('PUT', '/v1/me/interests', a.accessToken, { interests: ['musica', 'viajes'] });
    await s.api('PUT', '/v1/me/interests', b.accessToken, { interests: ['musica'] });

    const search = await s.api('GET', '/v1/users/search?q=creadora', b.accessToken);
    expect(search.body.users.some((u: any) => u.kivoraId === 'creadora_nueva')).toBe(true);

    const disc = await s.api('GET', '/v1/world/discover?interest=musica', b.accessToken);
    expect(disc.body.users.some((u: any) => u.kivoraId === 'creadora_nueva')).toBe(true);

    expect((await s.api('POST', '/v1/users/creadora_nueva/follow', b.accessToken)).status).toBe(200);
    const p = await s.api('GET', '/v1/users/creadora_nueva', b.accessToken);
    expect(p.body.profile.followers).toBe(1);
    expect(p.body.profile.isFollowing).toBe(true);
    await s.api('DELETE', '/v1/users/creadora_nueva/follow', b.accessToken);
    expect((await s.api('GET', '/v1/users/creadora_nueva', b.accessToken)).body.profile.followers).toBe(0);

    // Perfil privado: no aparece en búsqueda ni se puede seguir
    await s.api('PATCH', '/v1/me', a.accessToken, { isPublic: false });
    expect((await s.api('GET', '/v1/users/search?q=creadora', b.accessToken)).body.users.length).toBe(0);
    expect((await s.api('POST', '/v1/users/creadora_nueva/follow', b.accessToken)).status).toBe(404);
  });
});
