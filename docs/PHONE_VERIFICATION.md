# Número de teléfono y agenda

KIVORA identifica a cada persona por su número, como WhatsApp, para que la agenda del móvil muestre quién usa la app.

## Cómo funciona (opción gratuita, sin SMS)

1. La app pide al servidor un código de 6 dígitos (`POST /v1/phone/challenge`, caduca en 15 minutos).
2. La app abre WhatsApp con el mensaje `KIVORA 123456` ya escrito, dirigido al número de KIVORA.
3. El usuario lo envía. Meta avisa al servidor (`POST /v1/webhooks/whatsapp`, firmado con HMAC-SHA256).
4. El servidor comprueba la firma y el código, y guarda como verificado **el número que envió el mensaje**.
   Así no hace falta enviar SMS: WhatsApp ya garantiza que el remitente controla ese número.
5. La app recibe `phone.verified` en tiempo real (o lo ve al consultar `/v1/phone/status`).

Si otra cuenta verifica después el mismo número, el número pasa a esa cuenta (como cuando se cambia de móvil).

### Coste

Recibir mensajes en la WhatsApp Cloud API no cuesta nada y KIVORA no envía ningún mensaje para verificar.
Si durante el alta Meta pide añadir un método de pago, detente y revisa las condiciones antes de añadirlo.

## Agenda: quién usa KIVORA

- Solo se lee la agenda cuando el usuario pulsa **Buscar en mi agenda** y acepta el aviso y el permiso de Android.
- Los nombres no salen del móvil. Solo se envían los números, normalizados a formato internacional (`POST /v1/contacts/discover`, máx. 3000 por petición).
- El servidor **no guarda** esos números: solo responde cuáles pertenecen a cuentas verificadas.
- No aparecen quienes desactivaron "Que me encuentren por mi número" ni quienes te bloquearon.
- El número nunca se muestra en el perfil público.

## Configurar WhatsApp Cloud API (desde el móvil)

Necesitas un número que **no** tenga WhatsApp instalado (una SIM libre, o un fijo que pueda recibir una llamada o SMS de Meta).

1. Entra en https://developers.facebook.com con tu cuenta de Facebook y crea una app de tipo **Empresa** (Business).
2. Añade el producto **WhatsApp**. Meta crea una cuenta de WhatsApp Business de prueba.
3. En **WhatsApp > Configuración de la API**, añade tu número y verifícalo con el código que te envía Meta.
4. En **WhatsApp > Configuración > Webhook**:
   - URL de devolución de llamada: `https://<tu-servidor>/v1/webhooks/whatsapp`
   - Token de verificación: un texto que inventes (el mismo que pondrás en `WHATSAPP_VERIFY_TOKEN`).
   - Suscríbete al campo **messages**.
5. En **Configuración de la app > Básica**, copia la **Clave secreta de la app**.
6. En Render (pestaña Environment del servicio) añade, sin pegarlos en ningún chat:
   - `PHONE_VERIFICATION_PROVIDER` = `whatsapp`
   - `WHATSAPP_NUMBER` = el número de KIVORA, p. ej. `+34600000000`
   - `WHATSAPP_VERIFY_TOKEN` = el texto del paso 4
   - `WHATSAPP_APP_SECRET` = la clave del paso 5

   Pon estas variables **antes** de pulsar "Verificar y guardar" en el paso 4: Meta comprueba la URL en ese momento.

Mientras `PHONE_VERIFICATION_PROVIDER=none`, el número es opcional y nadie queda bloqueado.

## Modo de pruebas

`PHONE_VERIFICATION_PROVIDER=dev` acepta cualquier número sin comprobarlo (`POST /v1/phone/dev-verify`).
Está prohibido en producción salvo que se ponga `ALLOW_DEV_PHONE_VERIFICATION_IN_PRODUCTION=true` a propósito para una demo.
