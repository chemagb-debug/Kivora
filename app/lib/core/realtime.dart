import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api.dart';

enum RtState { disconnected, connecting, connected }

/// Conexión WebSocket única con reconexión automática. Las pantallas escuchan [events].
class Realtime {
  final ApiClient api;
  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  final _state = StreamController<RtState>.broadcast();
  RtState state = RtState.disconnected;
  bool _wanted = false;
  int _attempt = 0;
  Timer? _retry, _ping;
  final List<Map<String, dynamic>> _queue = [];

  Realtime(this.api);

  Stream<Map<String, dynamic>> get events => _events.stream;
  Stream<RtState> get states => _state.stream;

  void _setState(RtState s) {
    state = s;
    _state.add(s);
  }

  Future<void> connect() async {
    _wanted = true;
    if (state != RtState.disconnected) return;
    _setState(RtState.connecting);
    try {
      final token = await api.freshAccessToken();
      if (token == null) {
        _setState(RtState.disconnected);
        return;
      }
      final ch = WebSocketChannel.connect(Uri.parse(api.wsUrl));
      _ch = ch;
      await ch.ready.timeout(const Duration(seconds: 10));
      ch.sink.add(jsonEncode({'type': 'auth', 'token': token}));
      _sub = ch.stream.listen((raw) {
        final e = jsonDecode(raw as String) as Map<String, dynamic>;
        if (e['type'] == 'ready') {
          _attempt = 0;
          _setState(RtState.connected);
          for (final m in _queue) {
            ch.sink.add(jsonEncode(m));
          }
          _queue.clear();
        }
        _events.add(e);
      }, onDone: _onClosed, onError: (_) => _onClosed());
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 25), (_) => send({'type': 'ping'}));
    } catch (_) {
      _onClosed();
    }
  }

  void _onClosed() {
    final code = _ch?.closeCode;
    _sub?.cancel();
    _sub = null;
    _ch = null;
    _ping?.cancel();
    final wasConnected = state == RtState.connected;
    _setState(RtState.disconnected);
    if (wasConnected) _events.add({'type': 'connection.lost'});
    if (!_wanted || code == 4001) return;
    _attempt++;
    final delay = Duration(seconds: [1, 2, 4, 8, 15, 30][(_attempt - 1).clamp(0, 5)]);
    _retry?.cancel();
    _retry = Timer(delay, connect);
  }

  /// Envía un mensaje; si aún no hay conexión se encola (excepto pings).
  void send(Map<String, dynamic> msg) {
    if (state == RtState.connected && _ch != null) {
      _ch!.sink.add(jsonEncode(msg));
    } else if (msg['type'] != 'ping' && msg['type'] != 'typing') {
      _queue.add(msg);
      if (_wanted && state == RtState.disconnected) connect();
    }
  }

  void disconnect() {
    _wanted = false;
    _retry?.cancel();
    _ping?.cancel();
    _queue.clear();
    _ch?.sink.close();
    _sub?.cancel();
    _ch = null;
    _setState(RtState.disconnected);
  }
}
