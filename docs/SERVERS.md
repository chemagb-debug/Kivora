# Configuración de servidores (producción)

## Prueba rápida desde el móvil: Render (gratis)

Sin ordenador: todo se hace desde el navegador del móvil.

1. Abre https://render.com/deploy?repo=https://github.com/chemagb-debug/kivora
2. Regístrate en Render con **GitHub** y concede acceso al repositorio `kivora`.
3. Render lee `render.yaml` y propone crear `kivora-api` y `kivora-db` (plan Free). En `ADMIN_EMAILS` escribe el email con el que te registrarás en la app.
4. Pulsa **Deploy Blueprint** y espera a que `kivora-api` quede en verde (5–10 min la primera vez).
5. Copia la URL del servicio (p. ej. `https://kivora-api-xxxx.onrender.com`) y ponla en la app: icono de servidor → «Guardar y probar».

Limitaciones: el servicio se duerme tras 15 min sin uso (la primera petición tarda ~1 min) y la base de datos gratuita caduca a los 30 días. Para RETRO, regístrate con el email de `ADMIN_EMAILS`, solicita la verificación de edad y apruébala tú mismo en Perfil → Panel de moderación.

## Opción recomendada para empezar: un VPS en la UE

Un VPS con 2–4 vCPU y 4–8 GB de RAM soporta cómodamente la fase 1 (miles de usuarios). Proveedores europeos (RGPD): Hetzner, OVHcloud, Scaleway.

### Pasos

1. **Crear el servidor** con Ubuntu 24.04 y acceso por clave SSH. Abrir solo los puertos 22, 80 y 443.
2. **Instalar Docker**: `curl -fsSL https://get.docker.com | sh`
3. **Clonar el repositorio** y crear `.env` a partir de `.env.compose.example` con:
   ```
   NODE_ENV=production
   POSTGRES_PASSWORD=<aleatoria y larga>
   JWT_SECRET=<openssl rand -base64 48>
   AGE_VERIFICATION_PROVIDER=admin
   ADMIN_EMAILS=tu-email@dominio.com
   ```
   (`dev` está prohibido en producción: el servidor se niega a arrancar.)
4. **Quitar la publicación del puerto 8080** a Internet en `docker-compose.yml` (`127.0.0.1:8080:8080`) y poner delante un proxy con HTTPS. Con **Caddy** (certificados automáticos de Let's Encrypt):
   ```
   # /etc/caddy/Caddyfile
   api.tudominio.com {
       reverse_proxy 127.0.0.1:8080
   }
   ```
   Caddy gestiona también WebSocket (`/ws`) sin configuración extra.
5. **DNS**: registro A de `api.tudominio.com` a la IP del servidor.
6. `docker compose up -d --build` y comprobar `https://api.tudominio.com/health`.
7. Compilar la APK con `--dart-define=KIVORA_SERVER=https://api.tudominio.com` (o la variable `KIVORA_SERVER_URL` en GitHub).

### Copias de seguridad

```bash
# diaria, conservar 14 días (cron)
docker compose exec -T db pg_dump -U kivora -Fc kivora > /backups/kivora-$(date +%F).dump
find /backups -name 'kivora-*.dump' -mtime +14 -delete
```

Sube las copias cifradas a un almacenamiento de objetos externo (p. ej. con `rclone`). Prueba la restauración con `pg_restore` al menos una vez al mes.

### Mantenimiento

- Actualizaciones: `git pull && docker compose up -d --build` (las migraciones se aplican al arrancar).
- Logs: `docker compose logs -f api` (JSON, aptos para Loki / Grafana / Better Stack).
- Monitorización mínima: comprobar `/health` cada minuto (Uptime Kuma, Better Stack…).

## Alternativa sin administrar servidores

Backend en una plataforma de contenedores (Railway, Render, Fly.io, Google Cloud Run con WebSockets activados) y PostgreSQL gestionado (Neon, Supabase, Railway, Cloud SQL). El backend solo necesita las variables de `backend/.env.example` y el `Dockerfile` de `backend/`.

## Variables de entorno

Ver `backend/.env.example`. Ninguna clave va en el código.

| Variable | Obligatoria | Descripción |
|---|---|---|
| `DATABASE_URL` | sí | Conexión a PostgreSQL |
| `JWT_SECRET` | sí | ≥32 caracteres en producción |
| `RETRO_ANON_SECRET` | no | Secreto de los identificadores anónimos de RETRO |
| `AGE_VERIFICATION_PROVIDER` | no | `admin` (por defecto), `dev` (solo pruebas), `none` |
| `ADMIN_EMAILS` | no | Emails que serán administradores al registrarse |
| `MIN_REGISTRATION_AGE` | no | 14 por defecto (España) |
| `RETRO_MESSAGE_RETENTION_DAYS` | no | 7 por defecto |
| `ACCESS_TOKEN_TTL_SEC` / `REFRESH_TOKEN_TTL_DAYS` | no | 900 / 60 |
| `AUTH_RATE_LIMIT_PER_MIN` | no | Intentos de login/registro por minuto (10) |
| `CORS_ORIGIN` | no | `*` o lista separada por comas |
| `STORAGE_DRIVER` | no | `local` (por defecto) o `s3` |
| `UPLOAD_DIR` | no | Carpeta de adjuntos con `local` (en Docker: volumen `/app/data`) |
| `MAX_UPLOAD_MB` | no | 25 por defecto |
| `S3_BUCKET`, `S3_ENDPOINT`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | con `s3` | Para R2: endpoint `https://<ACCOUNT_ID>.r2.cloudflarestorage.com`, región `auto` |
| `STUN_URLS` | no | `stun:stun.l.google.com:19302` por defecto |
| `TURN_URLS`, `TURN_SECRET` | no | p. ej. `turn:turn.tudominio.com:3478?transport=udp,turns:turn.tudominio.com:5349`; el secreto es el `static-auth-secret` de coturn |
| `CLOUDFLARE_TURN_KEY_ID`, `CLOUDFLARE_TURN_API_TOKEN` | no | TURN gestionado de Cloudflare (alternativa a coturn). Tiene prioridad si está configurado |
| `CALL_RING_TIMEOUT_SEC` | no | 45 |
| `FCM_SERVICE_ACCOUNT_JSON` | no | JSON (o base64) de la cuenta de servicio de Firebase. Vacío = push desactivado |
| `TRANSLATION_PROVIDER` | no | `none` (por defecto), `deepl` o `libretranslate` |
| `DEEPL_API_KEY`, `DEEPL_API_URL` | con `deepl` | `https://api-free.deepl.com` (Free) o `https://api.deepl.com` (Pro) |
| `LIBRETRANSLATE_URL`, `LIBRETRANSLATE_API_KEY` | con `libretranslate` | URL de tu instancia |

## Servicios de la fase 2

### Adjuntos duraderos con Cloudflare R2
1. Cloudflare → R2 → *Create bucket* (`kivora-media`). No lo hagas público.
2. R2 → *Manage API tokens* → token con permiso *Object Read & Write* solo para ese bucket.
3. En el servidor: `STORAGE_DRIVER=s3`, `S3_BUCKET=kivora-media`, `S3_ENDPOINT=https://<ACCOUNT_ID>.r2.cloudflarestorage.com`, `S3_REGION=auto` y las dos claves.

En Render gratis **esto es necesario** si quieres conservar fotos y audios: su disco se borra en cada despliegue.

### TURN para llamadas: opción fácil, Cloudflare (sin servidor)
1. Cloudflare → **Realtime** → **TURN Server** → *Create*.
2. Copia el **Turn Token ID** y el **API Token** (empieza por `k1`).
3. En Render → kivora-api → *Environment*: añade `CLOUDFLARE_TURN_KEY_ID` y `CLOUDFLARE_TURN_API_TOKEN` y guarda.

El servidor pide a Cloudflare credenciales temporales para cada llamada; el token nunca llega a la app. Los primeros 1.000 GB al mes son gratis y después cuesta 0,05 $/GB ([precios](https://developers.cloudflare.com/realtime/pricing/)).

### TURN para llamadas: servidor propio (coturn)
En un VPS con IP pública (puertos 3478 UDP/TCP, 5349 TCP y el rango UDP 49152–65535):
```
# /etc/turnserver.conf
use-auth-secret
static-auth-secret=<SECRETO_LARGO_ALEATORIO>
realm=turn.tudominio.com
cert=/etc/letsencrypt/live/turn.tudominio.com/fullchain.pem
pkey=/etc/letsencrypt/live/turn.tudominio.com/privkey.pem
no-cli
```
Después: `TURN_URLS=turn:turn.tudominio.com:3478,turns:turn.tudominio.com:5349` y `TURN_SECRET=<el mismo secreto>`.

### Push (Firebase Cloud Messaging)
1. Crea un proyecto en Firebase y añade una app Android con el id `app.kivora.kivora`.
2. Servidor: *Configuración del proyecto → Cuentas de servicio → Generar nueva clave privada*; pega el JSON (en una línea o en base64) en `FCM_SERVICE_ACCOUNT_JSON`. **Nunca lo subas al repositorio.**
3. App: no hace falta `google-services.json`. En Firebase, en la app Android, copia estos cuatro datos (también aparecen dentro de `google-services.json`) y créalos en GitHub → repositorio → *Settings → Secrets and variables → Actions → Variables*:
   - `FIREBASE_API_KEY` (`current_key` en el JSON)
   - `FIREBASE_APP_ID` (`mobilesdk_app_id`, empieza por `1:`)
   - `FIREBASE_SENDER_ID` (`project_number`)
   - `FIREBASE_PROJECT_ID` (`project_id`)
4. La siguiente APK que compile GitHub Actions ya registra el dispositivo y recibe avisos con la app cerrada. Sin esas variables la app funciona igual, solo sin push.

### Traducción
- DeepL: crea una cuenta *DeepL API Free* y pon `TRANSLATION_PROVIDER=deepl` y `DEEPL_API_KEY`.
- LibreTranslate: `docker run -p 5000:5000 libretranslate/libretranslate` y `LIBRETRANSLATE_URL=http://host:5000`.
