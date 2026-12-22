import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int status;
  final String code;
  final String message;
  ApiException(this.status, this.code, this.message);
  @override
  String toString() => message;
}

/// Cliente HTTP del backend KIVORA con renovación automática del token de acceso.
class ApiClient {
  String baseUrl;
  String? accessToken;
  String? refreshToken;
  DateTime? accessExpiry;
  final String deviceName;

  /// Se llama cuando se emiten tokens nuevos (para guardarlos de forma segura).
  void Function(String? access, String? refresh)? onTokens;

  /// Se llama cuando la sesión deja de ser válida (revocada o caducada).
  void Function()? onSessionLost;

  final http.Client _http = http.Client();
  Future<void>? _refreshing;

  ApiClient(this.baseUrl, {this.deviceName = 'Android'});

  Uri _uri(String path, [Map<String, String>? query]) {
    final b = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$b$path').replace(queryParameters: (query == null || query.isEmpty) ? null : query);
  }

  String get wsUrl {
    final b = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return '${b.replaceFirst(RegExp(r'^http'), 'ws')}/ws';
  }

  void setTokens(Map<String, dynamic> t) {
    accessToken = t['accessToken'] as String?;
    refreshToken = t['refreshToken'] as String?;
    final exp = (t['expiresIn'] as num?)?.toInt() ?? 900;
    accessExpiry = DateTime.now().add(Duration(seconds: exp - 30));
    onTokens?.call(accessToken, refreshToken);
  }

  void clearTokens() {
    accessToken = null;
    refreshToken = null;
    accessExpiry = null;
    onTokens?.call(null, null);
  }

  /// Devuelve un token de acceso válido, renovándolo si hace falta.
  Future<String?> freshAccessToken() async {
    if (accessToken != null && accessExpiry != null && DateTime.now().isBefore(accessExpiry!)) return accessToken;
    if (refreshToken == null) return accessToken;
    await _refresh();
    return accessToken;
  }

  Future<void> _refresh() {
    return _refreshing ??= () async {
      try {
        final res = await _http
            .post(_uri('/v1/auth/refresh'), headers: {'content-type': 'application/json'}, body: jsonEncode({'refreshToken': refreshToken}))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          setTokens(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>);
        } else if (res.statusCode == 401) {
          clearTokens();
          onSessionLost?.call();
        }
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) => _send('POST', path, body: body ?? {});
  Future<dynamic> put(String path, [Object? body]) => _send('PUT', path, body: body ?? {});
  Future<dynamic> patch(String path, [Object? body]) => _send('PATCH', path, body: body ?? {});
  Future<dynamic> delete(String path, [Object? body]) => _send('DELETE', path, body: body);

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query, bool retried = false}) async {
    final isAuthCall = path.startsWith('/v1/auth/login') || path.startsWith('/v1/auth/register');
    final token = isAuthCall ? null : await freshAccessToken();
    final req = http.Request(method, _uri(path, query));
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['content-type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 20)));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'El servidor no responde. Revisa la conexión o la dirección del servidor.');
    } catch (_) {
      throw ApiException(0, 'network', 'No se puede conectar con el servidor KIVORA.');
    }
    if (res.statusCode == 401 && !retried && !isAuthCall && refreshToken != null) {
      final data = _tryJson(res.bodyBytes);
      final code = data is Map ? (data['error']?['code'] ?? '') : '';
      if (code == 'unauthorized') {
        accessExpiry = null;
        await _refresh();
        if (accessToken != null) return _send(method, path, body: body, query: query, retried: true);
      }
      if (code == 'session_revoked') {
        clearTokens();
        onSessionLost?.call();
      }
    }
    final data = _tryJson(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    final err = data is Map ? data['error'] : null;
    throw ApiException(res.statusCode, err?['code'] ?? 'error', err?['message'] ?? 'Error ${res.statusCode}');
  }

  /// Sube un archivo (multipart) a una conversación. Devuelve el JSON del archivo.
  Future<Map<String, dynamic>> upload(String conversationId, String filePath, String fileName, {String? kind, int? durationMs}) async {
    final token = await freshAccessToken();
    final req = http.MultipartRequest('POST', _uri('/v1/conversations/$conversationId/files'));
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    // Los campos van antes del archivo: el servidor los lee al procesar el archivo.
    if (kind != null) req.fields['kind'] = kind;
    if (durationMs != null) req.fields['durationMs'] = '$durationMs';
    req.files.add(await http.MultipartFile.fromPath('file', filePath, filename: fileName));
    http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(minutes: 5)));
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'La subida tardó demasiado.');
    } catch (_) {
      throw ApiException(0, 'network', 'No se pudo subir el archivo.');
    }
    final data = _tryJson(res.bodyBytes);
    if (res.statusCode == 201) return (data as Map<String, dynamic>)['file'] as Map<String, dynamic>;
    final err = data is Map ? data['error'] : null;
    throw ApiException(res.statusCode, err?['code'] ?? 'error', err?['message'] ?? 'Error ${res.statusCode}');
  }

  /// Descarga un adjunto. Si el servidor usa S3/R2 responde con una redirección a una URL firmada,
  /// que se pide SIN el token (no debe salir del servidor KIVORA).
  Future<List<int>> download(String path) async {
    final token = await freshAccessToken();
    final req = http.Request('GET', _uri(path))..followRedirects = false;
    if (token != null) req.headers['authorization'] = 'Bearer $token';
    var res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(minutes: 5)));
    if (res.statusCode == 301 || res.statusCode == 302 || res.statusCode == 307) {
      final loc = res.headers['location'];
      if (loc == null) throw ApiException(res.statusCode, 'redirect', 'Redirección no válida');
      res = await _http.get(Uri.parse(loc)).timeout(const Duration(minutes: 5));
    }
    if (res.statusCode != 200) {
      final data = _tryJson(res.bodyBytes);
      final err = data is Map ? data['error'] : null;
      final msg = err is Map ? err['message'] as String? : null;
      throw ApiException(res.statusCode, 'download_failed', msg ?? 'No se pudo descargar');
    }
    return res.bodyBytes;
  }

  dynamic _tryJson(List<int> bytes) {
    if (bytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }
}
