import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'models.dart';
import 'realtime.dart';
import 'media_cache.dart';
import 'calls.dart';
import 'notifications.dart';
import 'push.dart';

/// Dirección por defecto: 10.0.2.2 es el "localhost" del ordenador visto desde el emulador de Android.
/// En un móvil real se configura desde la pantalla de bienvenida (icono de servidor).
const kDefaultServer = String.fromEnvironment('KIVORA_SERVER', defaultValue: 'http://10.0.2.2:8080');

class Session extends ChangeNotifier {
  final _secure = const FlutterSecureStorage();
  late ApiClient api;
  late Realtime realtime;
  late MediaCache media;
  late CallController calls;
  late LocalNotifications notifications;
  late PushService push;
  Me? me;
  bool ready = false;
  Map<String, dynamic>? serverInfo;

  String get serverUrl => api.baseUrl;
  bool get loggedIn => me != null;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    api = ApiClient(prefs.getString('server_url') ?? kDefaultServer);
    api.onTokens = (a, r) {
      if (r == null) {
        _secure.delete(key: 'refresh_token');
      } else {
        _secure.write(key: 'refresh_token', value: r);
      }
    };
    api.onSessionLost = () {
      if (me != null) _clearLocal();
    };
    realtime = Realtime(api);
    media = MediaCache(api);
    calls = CallController(api, realtime);
    calls.addListener(notifyListeners);
    notifications = LocalNotifications(api, realtime);
    await notifications.init().catchError((_) {});
    push = PushService(api);
    await push.init();
    try {
      final refresh = await _secure.read(key: 'refresh_token');
      if (refresh != null) {
        api.refreshToken = refresh;
        final res = await api.get('/v1/me');
        me = Me.fromJson(res['user']);
        _applyMe();
        realtime.connect();
        unawaited(checkServer().catchError((_) => <String, dynamic>{}));
        unawaited(push.register());
      }
    } catch (_) {
      // Sin conexión o sesión caducada: se muestra la bienvenida
      if (api.refreshToken == null) me = null;
    }
    ready = true;
    notifyListeners();
  }

  Future<void> setServer(String url) async {
    url = url.trim();
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_url', url);
    api.baseUrl = url;
    serverInfo = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> checkServer() async {
    final info = await api.get('/v1/server-info') as Map<String, dynamic>;
    serverInfo = info;
    notifyListeners();
    return info;
  }

  Future<void> login(String email, String password) async {
    final res = await api.post('/v1/auth/login', {'email': email, 'password': password, 'deviceName': api.deviceName});
    _onAuth(res);
  }

  Future<void> register({required String email, required String password, required String displayName, required String kivoraId, required String birthDate}) async {
    final res = await api.post('/v1/auth/register', {
      'email': email, 'password': password, 'displayName': displayName, 'kivoraId': kivoraId, 'birthDate': birthDate, 'deviceName': api.deviceName,
    });
    _onAuth(res);
  }

  void _onAuth(dynamic res) {
    api.setTokens(res as Map<String, dynamic>);
    me = Me.fromJson(res['user']);
    _applyMe();
    realtime.connect();
    unawaited(checkServer().catchError((_) => <String, dynamic>{}));
    unawaited(notifications.requestPermission().catchError((_) {}));
    unawaited(push.register());
    notifyListeners();
  }

  void _applyMe() {
    notifications.myId = me?.id;
    notifications.showPreviews = me?.notifyPreviews ?? false;
  }

  /// Funciones que el servidor declara disponibles (fase 2: media, calls, translation, push).
  bool feature(String name) => serverInfo?['features']?[name] == true;

  /// El servidor exige número verificado y esta cuenta aún no lo tiene.
  bool get needsPhone => serverInfo?['phoneVerification']?['required'] == true && me != null && !me!.phoneVerified;
  String get phoneProvider => (serverInfo?['phoneVerification']?['provider'] as String?) ?? 'none';
  String get phoneRegion => (serverInfo?['phoneVerification']?['defaultRegion'] as String?) ?? 'ES';

  Future<void> reloadMe() async {
    final res = await api.get('/v1/me');
    me = Me.fromJson(res['user']);
    _applyMe();
    notifyListeners();
  }

  Future<void> updateProfile(Map<String, dynamic> patch) async {
    final res = await api.patch('/v1/me', patch);
    me = Me.fromJson(res['user']);
    _applyMe();
    notifyListeners();
  }

  Future<void> logout() async {
    await push.unregister();
    try {
      await api.post('/v1/auth/logout');
    } catch (_) {}
    _clearLocal();
  }

  Future<void> deleteAccount(String password) async {
    await api.delete('/v1/me', {'password': password});
    _clearLocal();
  }

  void _clearLocal() {
    if (calls.busy) calls.hangUp();
    realtime.disconnect();
    unawaited(media.clear());
    api.clearTokens();
    me = null;
    notifyListeners();
  }
}
