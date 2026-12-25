import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { mkdtemp, readdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { startServer } from './helpers.js';
import { processStorageDeletions } from '../src/routes/files.js';

let s: Awaited<ReturnType<typeof startServer>>;
let uploadDir: string;
beforeAll(async () => {
  uploadDir = await mkdtemp(path.join(tmpdir(), 'kivora-test-up-'));
  s = await startServer({ UPLOAD_DIR: uploadDir, STORAGE_DRIVER: 'local', MAX_UPLOAD_MB: '1', CALL_RING_TIMEOUT_SEC: '2', TRANSLATION_PROVIDER: 'none' });
});
afterAll(async () => { await s?.stop(); });

// PNG 1x1 real
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');

async function upload(base: string, token: string, convId: string, data: Buffer, name: string, fields: Record<string, string> = {}) {
  const form = new FormData();
  for (const [k, v] of Object.entries(fields)) form.append(k, v);
  form.append('file', new Blob([data]), name);
  const res = await fetch(`${base}/v1/conversations/${convId}/files`, { method: 'POST', headers: { authorization: `Bearer ${token}` }, body: form });
  return { status: res.status, body: await res.json() as any };
}

async function pair() {
  const a = await s.register();
  const b = await s.register();
  await s.api('POST', '/v1/contacts', a.accessToken, { kivoraId: b.user.kivoraId });
  const c = await s.api('POST', '/v1/conversations/direct', a.accessToken, { userId: b.user.id });
  return { a, b, convId: c.body.conversation.id as string };
}

const base = () => `http://127.0.0.1:${(s.app.server.address() as any).port}`;

describe('adjuntos', () => {
  it('sube una imagen, la envía y solo los miembros pueden descargarla', async () => {
    const { a, b, convId } = await pair();
    const up = await upload(base(), a.accessToken, convId, PNG, 'pixel.png');
    expect(up.status).toBe(201);
    expect(up.body.file.kind).toBe('image');
    expect(up.body.file.mime).toBe('image/png');

    const sent = await s.api('POST', `/v1/conversations/${convId}/messages`, a.accessToken, { fileId: up.body.file.id, body: 'mira' });
    expect(sent.status).toBe(201);
    expect(sent.body.message.kind).toBe('image');
    expect(sent.body.message.file.id).toBe(up.body.file.id);

    // No se puede reenviar el mismo archivo dos veces
    expect((await s.api('POST', `/v1/conversations/${convId}/messages`, a.accessToken, { fileId: up.body.file.id })).status).toBe(400);

    const list = await s.api('GET', `/v1/conversations/${convId}/messages`, b.accessToken);
    expect(list.body.messages.at(-1).file.url).toBe(`/v1/files/${up.body.file.id}`);

    const dl = await fetch(base() + `/v1/files/${up.body.file.id}`, { headers: { authorization: `Bearer ${b.accessToken}` } });
    expect(dl.status).toBe(200);
    expect(Buffer.from(await dl.arrayBuffer()).equals(PNG)).toBe(true);

    const part = await fetch(base() + `/v1/files/${up.body.file.id}`, { headers: { authorization: `Bearer ${b.accessToken}`, range: 'bytes=0-7' } });
    expect(part.status).toBe(206);
    expect((await part.arrayBuffer()).byteLength).toBe(8);

    const outsider = await s.register();
    expect((await fetch(base() + `/v1/files/${up.body.file.id}`, { headers: { authorization: `Bearer ${outsider.accessToken}` } })).status).toBe(404);
    expect((await fetch(base() + `/v1/files/${up.body.file.id}`)).status).toBe(401);
    expect((await upload(base(), outsider.accessToken, convId, PNG, 'x.png')).status).toBe(404);

    // Borrar el mensaje borra el adjunto del disco
    await s.api('DELETE', `/v1/messages/${sent.body.message.id}`, a.accessToken);
    expect((await fetch(base() + `/v1/files/${up.body.file.id}`, { headers: { authorization: `Bearer ${a.accessToken}` } })).status).toBe(404);
    await processStorageDeletions(s.app);
    const left = await readdir(path.join(uploadDir, 'c', convId)).catch(() => []);
    expect(left).not.toContain(up.body.file.id);
  });

  it('detecta el tipo por el contenido y rechaza ejecutables y archivos grandes', async () => {
    const { a, convId } = await pair();
    // Un ejecutable ELF disfrazado de foto
    const elf = Buffer.concat([Buffer.from([0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0]), Buffer.alloc(200)]);
    const r1 = await upload(base(), a.accessToken, convId, elf, 'foto.jpg');
    expect(r1.status).toBe(415);
    const r2 = await upload(base(), a.accessToken, convId, Buffer.from('hola, esto es texto'), 'nota.txt');
    expect(r2.status).toBe(201);
    expect(r2.body.file.kind).toBe('file');
    const r3 = await upload(base(), a.accessToken, convId, Buffer.from('sin extension conocida'), 'script.sh');
    expect(r3.status).toBe(415);
    const big = Buffer.concat([PNG, Buffer.alloc(1024 * 1024 + 10)]);
    const r4 = await upload(base(), a.accessToken, convId, big, 'grande.png');
    expect(r4.status).toBe(413);
  });

  it('publica en server-info lo que realmente está disponible', async () => {
    const r = await s.api('GET', '/v1/server-info');
    expect(r.body.features.media).toBe(true);
    expect(r.body.features.calls).toBe(true);
    expect(r.body.features.push).toBe(false);
    expect(r.body.features.translation).toBe(false);
    expect(r.body.features.e2ee).toBe(false);
  });

  it('la traducción responde 501 si no hay proveedor configurado', async () => {
    const { a, convId } = await pair();
    const m = await s.api('POST', `/v1/conversations/${convId}/messages`, a.accessToken, { body: 'Hello there' });
    const t = await s.api('POST', `/v1/messages/${m.body.message.id}/translate`, a.accessToken, { target: 'es' });
    expect(t.status).toBe(501);
    expect(t.body.error.code).toBe('translation_disabled');
  });

  it('guarda el token push y las preferencias', async () => {
    const a = await s.register();
    expect((await s.api('PUT', '/v1/me/push-token', a.accessToken, { token: 'x'.repeat(40), platform: 'android' })).body.pushEnabled).toBe(false);
    const p = await s.api('PATCH', '/v1/me', a.accessToken, { preferredLanguage: 'en', notifyPreviews: true });
    expect(p.body.user.preferredLanguage).toBe('en');
    expect(p.body.user.notifyPreviews).toBe(true);
  });
});

describe('llamadas', () => {
  it('señaliza una videollamada completa y deja registro en el chat', async () => {
    const { a, b, convId } = await pair();
    const ice = await s.api('GET', '/v1/calls/ice-servers', a.accessToken);
    expect(ice.body.iceServers[0].urls[0]).toMatch(/^stun:/);
    expect(ice.body.turn).toBe(false);

    const wa = await s.ws(a.accessToken);
    const wb = await s.ws(b.accessToken);
    wa.send({ type: 'call.invite', conversationId: convId, media: 'video' });
    const ringing = await wa.wait((e) => e.type === 'call.ringing');
    const incoming = await wb.wait((e) => e.type === 'call.incoming');
    expect(incoming.call.id).toBe(ringing.call.id);
    expect(incoming.from.id).toBe(a.user.id);
    const callId = ringing.call.id;

    wb.send({ type: 'call.accept', callId });
    await wa.wait((e) => e.type === 'call.accepted');

    wa.send({ type: 'call.signal', callId, data: { sdp: { type: 'offer', sdp: 'v=0...' } } });
    const offer = await wb.wait((e) => e.type === 'call.signal');
    expect(offer.data.sdp.type).toBe('offer');
    wb.send({ type: 'call.signal', callId, data: { candidate: { candidate: 'candidate:1 1 udp 1 1.2.3.4 5 typ host', sdpMid: '0', sdpMLineIndex: 0 } } });
    expect((await wa.wait((e) => e.type === 'call.signal')).data.candidate.sdpMid).toBe('0');

    // Un tercero no puede inyectar señales
    const c = await s.register();
    const wc = await s.ws(c.accessToken);
    wc.send({ type: 'call.signal', callId, data: { x: 1 } });
    expect((await wc.wait((e) => e.type === 'error')).code).toBe('call_not_found');

    wa.send({ type: 'call.end', callId });
    const ended = await wb.wait((e) => e.type === 'call.ended');
    expect(ended.reason).toBe('hangup');
    const logged = await wb.wait((e) => e.type === 'chat.message' && e.message.kind === 'call');
    expect(logged.message.meta.status).toBe('ended');
    expect(logged.message.body).toMatch(/^Videollamada · \d+:\d\d$/);
    wa.close(); wb.close(); wc.close();
  });

  it('marca como perdida la llamada no contestada y como ocupado si ya hay otra', async () => {
    const { a, b, convId } = await pair();
    const other = await pair();
    await s.api('POST', '/v1/contacts', other.a.accessToken, { kivoraId: b.user.kivoraId });
    const conv2 = await s.api('POST', '/v1/conversations/direct', other.a.accessToken, { userId: b.user.id });
    const wa = await s.ws(a.accessToken);
    const wb = await s.ws(b.accessToken);
    const wo = await s.ws(other.a.accessToken);
    wa.send({ type: 'call.invite', conversationId: convId, media: 'audio' });
    await wa.wait((e) => e.type === 'call.ringing');
    await wb.wait((e) => e.type === 'call.incoming');
    const missed = await wa.wait((e) => e.type === 'call.ended', 5000);
    expect(missed.reason).toBe('missed');
    const msg = await wb.wait((e) => e.type === 'chat.message' && e.message.kind === 'call');
    expect(msg.message.body).toBe('Llamada de voz perdida');

    // Ocupado
    wa.send({ type: 'call.invite', conversationId: convId, media: 'audio' });
    await wb.wait((e) => e.type === 'call.incoming');
    wo.send({ type: 'call.invite', conversationId: conv2.body.conversation.id, media: 'audio' });
    expect((await wo.wait((e) => e.type === 'call.ended')).reason).toBe('busy');
    // Rechazo
    const inc = await wa.wait((e) => e.type === 'call.ringing');
    wb.send({ type: 'call.reject', callId: inc.call.id });
    expect((await wa.wait((e) => e.type === 'call.ended')).reason).toBe('rejected');
    wa.close(); wb.close(); wo.close();
  });

  it('no permite llamadas de grupo todavía', async () => {
    const a = await s.register();
    const g = await s.api('POST', '/v1/conversations/group', a.accessToken, { title: 'G' });
    const wa = await s.ws(a.accessToken);
    wa.send({ type: 'call.invite', conversationId: g.body.conversation.id, media: 'audio' });
    expect((await wa.wait((e) => e.type === 'error')).code).toBe('group_calls_unavailable');
    wa.close();
  });
});

describe('invitaciones', () => {
  it('muestra la página de invitación sin datos personales y sin descarga si no está configurada', async () => {
    const a = await s.register({ kivoraId: 'invita_ana', displayName: 'Ana Secreta' });
    const page = await fetch(base() + '/i/invita_ana');
    expect(page.status).toBe(200);
    const html = await page.text();
    expect(html).toContain('@invita_ana');
    expect(html).not.toContain('Ana Secreta');
    expect(html).not.toContain(a.user.email);
    expect(html).not.toContain('/download/kivora.apk');
    const xss = await (await fetch(base() + '/i/%3Cscript%3E')).text();
    expect(xss).not.toContain('<script>');
    expect((await fetch(base() + '/download/kivora.apk')).status).toBe(404);
  });
});
