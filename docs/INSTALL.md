# Instalación y compilación

## 1. Backend en tu ordenador

### Opción A: Docker (recomendada)

```bash
cp .env.compose.example .env
# Edita .env: POSTGRES_PASSWORD, JWT_SECRET (openssl rand -base64 48),
# AGE_VERIFICATION_PROVIDER=dev para pruebas, ADMIN_EMAILS=tu-email
docker compose up -d --build
curl http://localhost:8080/health
```

### Opción B: sin Docker

Requisitos: Node 22+ y PostgreSQL 14+.

```bash
createdb kivora
cd backend
cp .env.example .env       # rellena DATABASE_URL y JWT_SECRET
npm ci
set -a; source .env; set +a
npm run dev                # aplica migraciones y arranca en :8080
```

Las migraciones (`backend/migrations/*.sql`) se aplican solas al arrancar. Crean las tablas y las 18 salas oficiales de RETRO.

### Primer administrador

Pon tu email en `ADMIN_EMAILS` **antes** de registrarte. Ese usuario verá el «Panel de moderación» en su perfil (verificaciones de edad y denuncias).

## 2. Instalar la APK

1. Descarga `kivora-*.apk` (artefacto de GitHub Actions o release).
2. En el móvil: Ajustes → Seguridad → permitir instalar apps de origen desconocido para tu navegador o gestor de archivos.
3. Abre la APK e instala.
4. En la bienvenida pulsa el icono de servidor (arriba a la derecha) y escribe:
   - Emulador Android: `http://10.0.2.2:8080`
   - Móvil en la misma Wi-Fi que el PC: `http://IP-DEL-PC:8080` (en Windows `ipconfig`, en Mac/Linux `ip addr`)
   - Servidor en Internet: `https://api.tudominio.com`
5. Pulsa «Guardar y probar». Debe aparecer «Conectado a KIVORA 0.1.0».

## 3. Compilar la APK tú mismo

Requisitos: Flutter 3.50.x, Android SDK (Android Studio) y JDK 17.

```bash
cd app
flutter pub get
flutter test
flutter build apk --release --dart-define=KIVORA_SERVER=https://api.tudominio.com
# Resultado: app/build/app/outputs/flutter-apk/app-release.apk
```

`KIVORA_SERVER` es solo la dirección por defecto; siempre se puede cambiar dentro de la app.

### Compilación automática (GitHub Actions)

`.github/workflows/ci.yml` se ejecuta en cada push: prueba el backend contra PostgreSQL, analiza y prueba la app y compila la APK (artefacto `kivora-apk`, 30 días). Al crear un tag `v*` publica además una release con la APK. Puedes fijar la URL por defecto con la variable de repositorio `KIVORA_SERVER_URL`.

### Firma para Google Play

La APK actual se firma con la clave de depuración (instalable, pero no apta para Play Store). Para publicar:

```bash
keytool -genkey -v -keystore kivora-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias kivora
```

Crea `app/android/key.properties` (no se sube al repositorio) y configura `signingConfigs.release` en `app/android/app/build.gradle.kts`. Para Play se genera un AAB: `flutter build appbundle`.
