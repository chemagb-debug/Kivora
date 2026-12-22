import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'api.dart';
import 'models.dart';

/// Caché local de adjuntos descargados (carpeta de caché de la app; Android la puede vaciar).
class MediaCache {
  final ApiClient api;
  final Map<String, Future<File>> _inflight = {};
  MediaCache(this.api);

  Future<Directory> _dir() async {
    final d = Directory('${(await getTemporaryDirectory()).path}/kivora_media');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _ext(FileRef f) {
    final dot = f.name.lastIndexOf('.');
    if (dot > 0 && dot > f.name.length - 7) return f.name.substring(dot);
    final sub = f.mime.split('/').last;
    return '.${sub.replaceAll(RegExp(r'[^a-z0-9]'), '')}';
  }

  Future<File> get(FileRef f) {
    return _inflight[f.id] ??= () async {
      try {
        final file = File('${(await _dir()).path}/${f.id}${_ext(f)}');
        if (await file.exists() && await file.length() > 0) return file;
        final bytes = await api.download(f.url);
        final tmp = File('${file.path}.part');
        await tmp.writeAsBytes(bytes, flush: true);
        return await tmp.rename(file.path);
      } finally {
        // Si falla, se podrá reintentar
        unawaited(Future.delayed(const Duration(milliseconds: 10), () => _inflight.remove(f.id)));
      }
    }();
  }

  /// Copia en caché un archivo que acabamos de enviar, para no descargarlo de nuevo.
  Future<void> seed(FileRef f, String localPath) async {
    try {
      final file = File('${(await _dir()).path}/${f.id}${_ext(f)}');
      if (!await file.exists()) await File(localPath).copy(file.path);
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      final d = await _dir();
      await d.delete(recursive: true);
    } catch (_) {}
  }
}
