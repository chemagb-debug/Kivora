import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api.dart';
import 'models.dart';
import 'realtime.dart';

/// Notificaciones locales del dispositivo.
/// Funcionan mientras KIVORA sigue viva en segundo plano (conexión en tiempo real abierta).
/// Con la app cerrada del todo hacen falta notificaciones push (FCM), que el servidor ya sabe enviar
/// pero que requieren un proyecto Firebase propio: ver docs/EXTERNAL_APIS.md.
class LocalNotifications with WidgetsBindingObserver {
  final ApiClient api;
  final Realtime rt;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  AppLifecycleState _life = AppLifecycleState.resumed;
  StreamSubscription? _sub;

  /// Conversación abierta ahora mismo (no se avisa de sus mensajes si la app está en primer plano).
  String? openConversationId;
  String? myId;
  bool showPreviews = false;

  /// Al tocar una notificación de chat.
  void Function(String conversationId)? onOpenConversation;

  LocalNotifications(this.api, this.rt);

  bool get _foreground => _life == AppLifecycleState.resumed;

  Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    WidgetsBinding.instance.addObserver(this);
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null && p.startsWith('chat:')) onOpenConversation?.call(p.substring(5));
      },
    );
    _ready = true;
    _sub = rt.events.listen(_onEvent);
  }

  Future<void> requestPermission() async {
    if (!_ready) return;
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _life = state;

  Future<void> _onEvent(Map<String, dynamic> e) async {
    try {
      if (e['type'] == 'chat.message') {
        final m = ChatMessage.fromJson(e['message']);
        if (m.senderId == null || m.senderId == myId || m.kind == 'system') return;
        if (_foreground && openConversationId == m.conversationId) return;
        if (_foreground) return; // en primer plano basta con el contador de no leídos
        final r = await api.get('/v1/conversations/${m.conversationId}');
        final c = Conversation.fromJson(r['conversation']);
        final sender = c.members.where((x) => x.id == m.senderId).firstOrNull?.displayName ?? 'KIVORA';
        final title = c.isGroup ? '$sender · ${c.title ?? 'Grupo'}' : sender;
        final body = showPreviews ? messagePreview(m.kind, m.body) : 'Nuevo mensaje';
        await _plugin.show(
          id: m.conversationId.hashCode & 0x7fffffff,
          title: title,
          body: body,
          payload: 'chat:${m.conversationId}',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('messages', 'Mensajes',
                channelDescription: 'Mensajes nuevos de tus chats', importance: Importance.high, priority: Priority.high),
          ),
        );
      } else if (e['type'] == 'call.incoming' && !_foreground) {
        final from = (e['from'] as Map?) ?? {};
        final video = e['call']?['media'] == 'video';
        await _plugin.show(
          id: 777,
          title: from['displayName'] ?? 'KIVORA',
          body: video ? 'Videollamada entrante' : 'Llamada entrante',
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('calls', 'Llamadas',
                channelDescription: 'Llamadas y videollamadas entrantes',
                importance: Importance.max, priority: Priority.max, category: AndroidNotificationCategory.call, timeoutAfter: 45000),
          ),
        );
      } else if (e['type'] == 'call.ended') {
        await _plugin.cancel(id: 777);
      }
    } catch (_) {
      // Una notificación fallida nunca debe romper la app
    }
  }

  Future<void> cancelConversation(String conversationId) async {
    if (_ready) await _plugin.cancel(id: conversationId.hashCode & 0x7fffffff);
  }

  void dispose() {
    _sub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}
