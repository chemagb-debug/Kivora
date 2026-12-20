import 'dart:async';
import 'dart:io';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// Contenido de un adjunto dentro de una burbuja de chat.
class AttachmentView extends StatelessWidget {
  final FileRef file;
  final bool mine;
  const AttachmentView({super.key, required this.file, required this.mine});

  @override
  Widget build(BuildContext context) {
    switch (file.kind) {
      case 'image':
        return _ImageAttachment(file);
      case 'video':
        return _VideoAttachment(file);
      case 'audio':
        return AudioAttachment(file: file, mine: mine);
      default:
        return _FileAttachment(file);
    }
  }
}

class _ImageAttachment extends StatelessWidget {
  final FileRef file;
  const _ImageAttachment(this.file);
  @override
  Widget build(BuildContext context) {
    final cache = context.read<Session>().media;
    return FutureBuilder<File>(
      future: cache.get(file),
      builder: (context, snap) {
        Widget child;
        if (snap.hasData) {
          child = GestureDetector(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ImageViewer(file: snap.data!, name: file.name))),
            child: Hero(tag: 'img-${file.id}', child: Image.file(snap.data!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const _Broken())),
          );
        } else if (snap.hasError) {
          child = const _Broken();
        } else {
          child = Container(color: Colors.black26, height: 200, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 320, minWidth: 160), child: child),
        );
      },
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken();
  @override
  Widget build(BuildContext context) => Container(
        height: 120,
        color: Colors.black26,
        alignment: Alignment.center,
        child: const Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.broken_image_outlined, color: K.textDim),
          SizedBox(height: 4),
          Text('No disponible', style: TextStyle(color: K.textDim, fontSize: 12)),
        ]),
      );
}

class ImageViewer extends StatelessWidget {
  final File file;
  final String name;
  const ImageViewer({super.key, required this.file, required this.name});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, title: Text(name, style: const TextStyle(fontSize: 14))),
        body: Center(
          child: InteractiveViewer(maxScale: 5, child: Image.file(file)),
        ),
      );
}

class _VideoAttachment extends StatelessWidget {
  final FileRef file;
  const _VideoAttachment(this.file);
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoScreen(file: file))),
        child: Container(
          width: 220,
          height: 150,
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(12)),
          child: Stack(children: [
            const Center(child: Icon(Icons.play_circle_fill, size: 56, color: Colors.white)),
            Positioned(
              left: 10,
              bottom: 8,
              child: Text(
                ['Vídeo', if (file.durationMs != null) durationLabel(file.durationMs!), file.sizeLabel].join(' · '),
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ]),
        ),
      );
}

class VideoScreen extends StatefulWidget {
  final FileRef file;
  const VideoScreen({super.key, required this.file});
  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _c;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final f = await context.read<Session>().media.get(widget.file);
      final c = VideoPlayerController.file(f);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
      c.addListener(() { if (mounted) setState(() {}); });
      await c.play();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: Text(widget.file.name, style: const TextStyle(fontSize: 14))),
      body: _error != null
          ? const Center(child: Text('No se pudo reproducir el vídeo', style: TextStyle(color: K.textDim)))
          : c == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Expanded(
                    child: Center(
                      child: GestureDetector(
                        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
                        child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
                      ),
                    ),
                  ),
                  VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: K.turquoise)),
                  Row(children: [
                    IconButton(
                      icon: Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white),
                      onPressed: () => c.value.isPlaying ? c.pause() : c.play(),
                    ),
                    Text('${durationLabel(c.value.position.inMilliseconds)} / ${durationLabel(c.value.duration.inMilliseconds)}', style: const TextStyle(color: Colors.white70)),
                  ]),
                  SizedBox(height: MediaQuery.of(context).padding.bottom),
                ]),
    );
  }
}

/// Reproductor de notas de voz.
class AudioAttachment extends StatefulWidget {
  final FileRef file;
  final bool mine;
  const AudioAttachment({super.key, required this.file, required this.mine});
  @override
  State<AudioAttachment> createState() => _AudioAttachmentState();
}

class _AudioAttachmentState extends State<AudioAttachment> {
  AudioPlayer? _player;
  bool _loading = false;
  Duration _pos = Duration.zero;
  Duration? _dur;
  final List<StreamSubscription> _subs = [];

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_player != null) {
      final p = _player!;
      if (p.playing) {
        await p.pause();
      } else {
        if (p.processingState == ProcessingState.completed) await p.seek(Duration.zero);
        unawaited(p.play());
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final f = await context.read<Session>().media.get(widget.file);
      final p = AudioPlayer();
      _dur = await p.setFilePath(f.path);
      _subs.add(p.positionStream.listen((d) { if (mounted) setState(() => _pos = d); }));
      _subs.add(p.playerStateStream.listen((st) {
        if (st.processingState == ProcessingState.completed) {
          p.pause();
          p.seek(Duration.zero);
        }
        if (mounted) setState(() {});
      }));
      _player = p;
      unawaited(p.play());
    } catch (e) {
      if (mounted) showError(context, 'No se pudo reproducir la nota de voz');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur ?? (widget.file.durationMs != null ? Duration(milliseconds: widget.file.durationMs!) : null);
    final playing = _player?.playing ?? false;
    final progress = (total == null || total.inMilliseconds == 0) ? 0.0 : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return SizedBox(
      width: 230,
      child: Row(children: [
        SizedBox(
          width: 40,
          height: 40,
          child: _loading
              ? const Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 36, color: widget.mine ? Colors.white : K.turquoise),
                  onPressed: _toggle,
                ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6), overlayShape: SliderComponentShape.noOverlay),
              child: Slider(
                value: progress,
                activeColor: widget.mine ? Colors.white : K.turquoise,
                inactiveColor: Colors.white24,
                onChanged: _player == null || total == null ? null : (v) => _player!.seek(Duration(milliseconds: (v * total.inMilliseconds).round())),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              playing || _pos > Duration.zero ? durationLabel(_pos.inMilliseconds) : (total != null ? durationLabel(total.inMilliseconds) : 'Nota de voz'),
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _FileAttachment extends StatefulWidget {
  final FileRef file;
  const _FileAttachment(this.file);
  @override
  State<_FileAttachment> createState() => _FileAttachmentState();
}

class _FileAttachmentState extends State<_FileAttachment> {
  bool _busy = false;

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      final f = await context.read<Session>().media.get(widget.file);
      final r = await OpenFilex.open(f.path, type: widget.file.mime);
      if (r.type != ResultType.done && mounted) showError(context, 'No hay ninguna app para abrir este archivo');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    final icon = f.mime == 'application/pdf'
        ? Icons.picture_as_pdf_outlined
        : f.mime.startsWith('text/')
            ? Icons.description_outlined
            : f.mime.contains('zip') || f.mime.contains('7z')
                ? Icons.folder_zip_outlined
                : Icons.insert_drive_file_outlined;
    return InkWell(
      onTap: _busy ? null : _open,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 240,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          _busy ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon, size: 28, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              Text(f.sizeLabel, style: const TextStyle(fontSize: 11, color: Colors.white70)),
            ]),
          ),
        ]),
      ),
    );
  }
}
