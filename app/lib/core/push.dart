import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api.dart';

/// Configuración de Firebase inyectada al compilar (--dart-define). No son claves secretas:
/// identifican el proyecto Firebase del dueño de KIVORA. Sin ellas, el push queda desactivado.
const _fbApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _fbAppId = String.fromEnvironment('FIREBASE_APP_ID');
const _fbSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _fbProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

bool get pushConfigured => _fbApiKey.isNotEmpty && _fbAppId.isNotEmpty && _fbSenderId.isNotEmpty && _fbProjectId.isNotEmpty;

const _options = FirebaseOptions(apiKey: _fbApiKey, appId: _fbAppId, messagingSenderId: _fbSenderId, projectId: _fbProjectId);

/// Muestra la notificación de un mensaje de datos de FCM (la app puede estar cerrada).
Future<void> _showFromData(Map<String, dynamic> data) async {
  final plugin = FlutterLocalNotificationsPlugin();
  await plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  final type = data['type'];
  if (type == 'call.incoming') {
    await plugin.show(
      id: 777,
      title: data['title'] ?? 'KIVORA',
      body: data['body'] ?? 'Llamada entrante',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('calls', 'Llamadas',
            channelDescription: 'Llamadas y videollamadas entrantes',
            importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.call, timeoutAfter: 45000),
      ),
    );
  } else if (type == 'chat.message') {
    final conv = (data['conversationId'] ?? '') as String;
    await plugin.show(
      id: conv.hashCode & 0x7fffffff,
      title: data['title'] ?? 'KIVORA',
      body: data['body'] ?? 'Nuevo mensaje',
      payload: 'chat:$conv',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('messages', 'Mensajes',
            channelDescription: 'Mensajes nuevos de tus chats', importance: Importance.high, priority: Priority.high),
      ),
    );
  }
}

@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: _options);
  await _showFromData(message.data);
}

/// Notificaciones push con la app cerrada (Firebase Cloud Messaging).
class PushService {
  final ApiClient api;
  bool _ready = false;
  StreamSubscription? _refreshSub, _fgSub;
  PushService(this.api);

  bool get enabled => _ready;

  Future<void> init() async {
    if (!pushConfigured || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp(options: _options);
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      // Con la app abierta, el servidor no envía push (usa el tiempo real); por si acaso, se muestra igual.
      _fgSub = FirebaseMessaging.onMessage.listen((m) => _showFromData(m.data));
      _ready = true;
    } catch (e) {
      debugPrint('Firebase no se pudo iniciar: $e');
    }
  }

  /// Registra el token de este dispositivo en el servidor (tras iniciar sesión).
  Future<void> register() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await api.put('/v1/me/push-token', {'token': token, 'platform': 'android'});
      _refreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((t) {
        api.put('/v1/me/push-token', {'token': t, 'platform': 'android'}).catchError((_) => null);
      });
    } catch (e) {
      debugPrint('No se pudo registrar el push: $e');
    }
  }

  /// Al cerrar sesión: el servidor deja de enviar a este dispositivo.
  Future<void> unregister() async {
    if (!_ready) return;
    try {
      await api.delete('/v1/me/push-token');
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  void dispose() {
    _refreshSub?.cancel();
    _fgSub?.cancel();
  }
}
