# Servicios y APIs externas

La fase 1 y la fase 2 **no dependen de ningún servicio externo de pago** para funcionar: basta un servidor con Node y PostgreSQL. Los servicios de la fase 2 (R2, TURN, FCM, DeepL) mejoran la experiencia y se activan con variables de entorno; sin ellos, la función correspondiente queda desactivada o limitada, nunca simulada. Estos son los servicios que se necesitarán después. La app no simula ninguno: las secciones correspondientes aparecen como «Fase N».

| Fase | Necesidad | Opciones evaluadas | Recomendación inicial | Qué hace falta |
|---|---|---|---|---|
| 1 | Servidor + BD | VPS UE (Hetzner/OVH/Scaleway), Railway/Render + Neon/Supabase | VPS UE con Docker | Cuenta y dominio |
| 1 | Verificación de edad | EUDI Wallet / app UE de verificación de edad, Yoti, Didit, Veriff | Modo `admin` en piloto → proveedor con doble anonimato | Contrato y claves API |
| 2 | Notificaciones push | Firebase Cloud Messaging (Android/iOS) | FCM (gratuito). **Integrado en servidor y app** | Proyecto Firebase propio: cuenta de servicio (`FCM_SERVICE_ACCOUNT_JSON`) y 4 variables `FIREBASE_*` en GitHub |
| 2 | Llamadas 1 a 1 | WebRTC directo + STUN/TURN | **Implementado**: STUN público por defecto + TURN: **Cloudflare Realtime TURN** (1.000 GB/mes gratis, `CLOUDFLARE_TURN_*`) o **coturn** propio (`TURN_URLS`, `TURN_SECRET`) | Cuenta Cloudflare (la misma de R2) o un VPS con coturn |
| 2 | Llamadas de grupo, compartir pantalla | LiveKit Cloud o autoalojado, Agora, Daily, Twilio | **LiveKit** (código abierto, se puede autoalojar después) | Claves API de LiveKit |
| 2 | Audios, fotos, vídeos y archivos | Cloudflare R2, Backblaze B2, AWS S3, Wasabi | **Implementado** con cualquier S3 compatible; recomendado **Cloudflare R2** (sin coste de salida) | Cuenta Cloudflare, bucket y claves (`S3_*`) |
| 2 | Traducción | DeepL, LibreTranslate, Google | **Implementado**: DeepL (API Free: 500.000 caracteres/mes gratis) o LibreTranslate autoalojado | Clave `DEEPL_API_KEY` o URL de LibreTranslate |
| 2 | Transcripción | Whisper (autoalojado), Deepgram, Google | Pendiente | Claves del proveedor elegido |
| 2 | Cifrado de extremo a extremo | libsignal (biblioteca, no servicio) | libsignal | — |
| 3 | Directos y procesado de vídeo | LiveKit (Egress/HLS), Mux, Cloudflare Stream | LiveKit + R2 + CDN | Claves |
| 4 | IA | Anthropic Claude, OpenAI, Google Gemini, modelos abiertos | Capa multi-proveedor | Claves API por proveedor |
| 5 | Pagos | Stripe Connect, Google Play Billing, Apple IAP | Stripe Connect (web/creadores) + facturación de las tiendas para bienes digitales en la app | Cuentas de comerciante, cumplimiento de políticas de Google Play y Apple |
| — | Correo (verificación de email, recuperación) | Amazon SES, Postmark, Brevo | Pendiente | Dominio verificado |
| — | Errores y métricas | Sentry, Grafana Cloud, Better Stack | Pendiente | Cuenta |

## WhatsApp Cloud API (verificación del número)

- Para qué: verificar el número de cada usuario sin enviar SMS. El usuario envía `KIVORA <código>` al número de KIVORA.
- Coste: opción gratuita (solo se reciben mensajes; KIVORA no envía ninguno).
- Necesita: cuenta de Meta for Developers, app de tipo Empresa con el producto WhatsApp y un número sin WhatsApp.
- Variables: `PHONE_VERIFICATION_PROVIDER=whatsapp`, `WHATSAPP_NUMBER`, `WHATSAPP_VERIFY_TOKEN`, `WHATSAPP_APP_SECRET`.
- Guía paso a paso: [PHONE_VERIFICATION.md](PHONE_VERIFICATION.md).
- Estado: integración implementada y probada con avisos firmados simulados en los tests; pendiente de conectar la cuenta real.
