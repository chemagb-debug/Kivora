import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createHmac } from 'node:crypto';
import { startServer } from './helpers.js';

let s: Awaited<ReturnType<typeof startServer>>;
const SECRET = 'app-secret-de-prueba';
beforeAll(async () => {
  s = await startServer({
    PHONE_VERIFICATION_PROVIDER: 'whatsapp', WHATSAPP_NUMBER: '+34 600 000 000',
    WHATSAPP_VERIFY_TOKEN: 'token-verificacion', WHATSAPP_APP_SECRET: SECRET,
  });
});
afterAll(async () => { await s?.stop(); });
const base = () => `http://127.0.0.1:${(s.app.server.address() as any).port}`;

async function webhook(from: string, text: string, secret = SECRET) {
  const body = JSON.stringify({ object: 'whatsapp_business_account', entry: [{ changes: [{ value: { messages: [{ from, type: 'text', text: { body: text } }] } }] }] });
  const sig = 'sha256=' + createHmac('sha256', secret).update(body).digest('hex');
  return fetch(base() + '/v1/webhooks/whatsapp', { method: 'POST', headers: { 'content-type': 'application/json', 'x-hub-signature-256': sig }, body });
}

describe('verificación de teléfono por WhatsApp', () => {
  it('responde al apretón de manos del webhook solo con el token correcto', async () => {
    const ok = await fetch(base() + '/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=token-verificacion&hub.challenge=12345');
    expect(await ok.text()).toBe('12345');
    expect((await fetch(base() + '/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=malo&hub.challenge=1')).status).toBe(403);
  });

  it('verifica el número del remitente con el código y avisa en tiempo real', async () => {
    const a = await s.register();
    const info = await s.api('GET', '/v1/server-info');
    expect(info.body.phoneVerification).toMatchObject({ provider: 'whatsapp', required: true });
    const ch = await s.api('POST', '/v1/phone/challenge', a.accessToken);
    expect(ch.body.whatsappUrl).toBe(`https://wa.me/34600000000?text=${encodeURIComponent('KIVORA ' + ch.body.code)}`);
    const w = await s.ws(a.accessToken);
    // Firma incorrecta: se rechaza y no verifica
    expect((await webhook('34611111111', `KIVORA ${ch.body.code}`, 'otro')).status).toBe(401);
    expect((await s.api('GET', '/v1/phone/status', a.accessToken)).body.verified).toBe(false);
    expect((await webhook('34611111111', `Hola! KIVORA ${ch.body.code}`)).status).toBe(200);
    expect((await w.wait((e) => e.type === 'phone.verified')).phone).toBe('+34611111111');
    const me = await s.api('GET', '/v1/me', a.accessToken);
    expect(me.body.user).toMatchObject({ phone: '+34611111111', phoneVerified: true });
    // El código no se puede reutilizar
    const b = await s.register();
    await webhook('34622222222', `KIVORA ${ch.body.code}`);
    expect((await s.api('GET', '/v1/phone/status', b.accessToken)).body.verified).toBe(false);
    w.close();
  });

  it('el número pasa a la última cuenta que lo verifica y nunca aparece en el perfil público', async () => {
    const a = await s.register({ kivoraId: 'tel_a' });
    const b = await s.register({ kivoraId: 'tel_b' });
    const ca = await s.api('POST', '/v1/phone/challenge', a.accessToken);
    await webhook('34633333333', `KIVORA ${ca.body.code}`);
    const cb = await s.api('POST', '/v1/phone/challenge', b.accessToken);
    await webhook('34633333333', `KIVORA ${cb.body.code}`);
    expect((await s.api('GET', '/v1/phone/status', a.accessToken)).body.verified).toBe(false);
    expect((await s.api('GET', '/v1/phone/status', b.accessToken)).body.phone).toBe('+34633333333');
    const prof = await s.api('GET', '/v1/users/tel_b', a.accessToken);
    expect(JSON.stringify(prof.body)).not.toContain('34633333333');
    expect((await s.api('POST', '/v1/phone/dev-verify', a.accessToken, { phone: '+34600000001' })).status).toBe(404);
  });

  it('descubre qué contactos de la agenda usan KIVORA, respetando privacidad y bloqueos', async () => {
    const me = await s.register();
    const amiga = await s.register({ kivoraId: 'amiga_tel' });
    const oculto = await s.register({ kivoraId: 'oculto_tel' });
    const bloqueador = await s.register({ kivoraId: 'bloq_tel' });
    for (const [u, n] of [[amiga, '34644444444'], [oculto, '34655555555'], [bloqueador, '34666666666']] as const) {
      const c = await s.api('POST', '/v1/phone/challenge', u.accessToken);
      await webhook(n, `KIVORA ${c.body.code}`);
    }
    await s.api('PATCH', '/v1/me', oculto.accessToken, { phoneDiscoverable: false });
    await s.api('POST', '/v1/blocks', bloqueador.accessToken, { userId: me.user.id });
    const r = await s.api('POST', '/v1/contacts/discover', me.accessToken, { phones: ['+34644444444', '+34655555555', '+34666666666', '+34699999999'] });
    expect(r.status).toBe(200);
    expect(r.body.matches.map((m: any) => m.user.kivoraId)).toEqual(['amiga_tel']);
    expect(r.body.matches[0].phone).toBe('+34644444444');
    expect((await s.api('POST', '/v1/contacts/discover', me.accessToken, { phones: ['600111222'] })).status).toBe(400);
  });
});
