# Servicios y APIs externas

La fase 1 **no depende de ningún servicio externo de pago**: solo un servidor con Node y PostgreSQL. Estos son los servicios que se necesitarán después. La app no simula ninguno: las secciones correspondientes aparecen como «Fase N».

| Fase | Necesidad | Opciones evaluadas | Recomendación inicial | Qué hace falta |
|---|---|---|---|---|
| 1 | Servidor + BD | VPS UE (Hetzner/OVH/Scaleway), Railway/Render + Neon/Supabase | VPS UE con Docker | Cuenta y dominio |
| 1 | Verificación de edad | EUDI Wallet / app UE de verificación de edad, Yoti, Didit, Veriff | Modo `admin` en piloto → proveedor con doble anonimato | Contrato y claves API |
| 2 | Notificaciones push | Firebase Cloud Messaging (Android/iOS) | FCM (gratuito) | Proyecto Firebase, `google-services.json`, cuenta de servicio |
| 2 | Llamadas y videollamadas, compartir pantalla | LiveKit Cloud o autoalojado, Agora, Daily, Twilio | **LiveKit** (código abierto, se puede autoalojar después) | Claves API de LiveKit |
| 2 | Audios, fotos, vídeos y archivos | Cloudflare R2, Backblaze B2, AWS S3, Wasabi | **Cloudflare R2** (sin coste de salida) | Cuenta Cloudflare, bucket y claves |
| 2 | Transcripción y traducción | Whisper (autoalojado), Deepgram, Google, DeepL, LLM | Proveedor configurable | Claves del proveedor elegido |
| 2 | Cifrado de extremo a extremo | libsignal (biblioteca, no servicio) | libsignal | — |
| 3 | Directos y procesado de vídeo | LiveKit (Egress/HLS), Mux, Cloudflare Stream | LiveKit + R2 + CDN | Claves |
| 4 | IA | Anthropic Claude, OpenAI, Google Gemini, modelos abiertos | Capa multi-proveedor | Claves API por proveedor |
| 5 | Pagos | Stripe Connect, Google Play Billing, Apple IAP | Stripe Connect (web/creadores) + facturación de las tiendas para bienes digitales en la app | Cuentas de comerciante, cumplimiento de políticas de Google Play y Apple |
| — | Correo (verificación de email, recuperación) | Amazon SES, Postmark, Brevo | Pendiente | Dominio verificado |
| — | Errores y métricas | Sentry, Grafana Cloud, Better Stack | Pendiente | Cuenta |
