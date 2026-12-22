import 'dart:async';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/calls.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../ui/widgets.dart';

/// Pantalla de llamada (entrante, saliente o en curso). Se cierra sola al terminar.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});
  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _tick;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _status(CallController c) {
    switch (c.phase) {
      case CallPhase.outgoing:
        return c.callId == null ? 'Llamando…' : 'Sonando…';
      case CallPhase.incoming:
        return c.video ? 'Videollamada entrante' : 'Llamada entrante';
      case CallPhase.connecting:
        return 'Conectando…';
      case CallPhase.active:
        final d = DateTime.now().difference(c.connectedAt ?? DateTime.now());
        return durationLabel(d.inMilliseconds);
      case CallPhase.ended:
        return c.endLabel;
      case CallPhase.idle:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<Session>().calls;
    if ((c.phase == CallPhase.idle || c.phase == CallPhase.ended) && !_closing) {
      _closing = true;
      final nav = Navigator.of(context);
      Future.delayed(Duration(milliseconds: c.phase == CallPhase.ended ? 1200 : 0), () {
        if (mounted) nav.maybePop();
      });
    }
    final peer = c.peer ?? const CallPeer('', 'KIVORA', '#8B5CF6');
    final showRemoteVideo = c.video && c.phase == CallPhase.active && c.remoteRenderer.srcObject != null;
    return PopScope(
      canPop: !c.busy,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          if (showRemoteVideo)
            RTCVideoView(c.remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else
            const DecoratedBox(decoration: BoxDecoration(gradient: K.privateGrad), child: SizedBox.expand()),
          if (c.video && c.camOn && c.phase != CallPhase.incoming && c.phase != CallPhase.ended)
            Positioned(
              right: 16,
              top: MediaQuery.of(context).padding.top + 16,
              width: 110,
              height: 160,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: RTCVideoView(c.localRenderer, mirror: c.frontCamera, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
              ),
            ),
          SafeArea(
            child: Column(children: [
              const SizedBox(height: 48),
              if (!showRemoteVideo) KAvatar(name: peer.name, color: peer.color, size: 110),
              const SizedBox(height: 16),
              Text(peer.name, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 8, color: Colors.black54)])),
              const SizedBox(height: 6),
              Text(_status(c), style: const TextStyle(fontSize: 16, color: Colors.white70, shadows: [Shadow(blurRadius: 8, color: Colors.black54)])),
              const Spacer(),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Audio y vídeo cifrados en tránsito (DTLS-SRTP). KIVORA no graba las llamadas.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
              ),
              const SizedBox(height: 16),
              if (c.phase == CallPhase.incoming)
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _RoundButton(icon: Icons.call_end, color: K.danger, label: 'Rechazar', onTap: c.reject),
                  _RoundButton(icon: c.video ? Icons.videocam : Icons.call, color: const Color(0xFF16A34A), label: 'Aceptar', onTap: c.accept),
                ])
              else if (c.phase != CallPhase.ended)
                Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 16, children: [
                  _RoundButton(icon: c.micOn ? Icons.mic : Icons.mic_off, color: c.micOn ? Colors.white24 : Colors.white, iconColor: c.micOn ? Colors.white : Colors.black, label: c.micOn ? 'Silenciar' : 'Activar', onTap: c.toggleMic),
                  if (c.video) _RoundButton(icon: c.camOn ? Icons.videocam : Icons.videocam_off, color: c.camOn ? Colors.white24 : Colors.white, iconColor: c.camOn ? Colors.white : Colors.black, label: 'Cámara', onTap: c.toggleCamera),
                  if (c.video) _RoundButton(icon: Icons.cameraswitch_outlined, color: Colors.white24, label: 'Girar', onTap: c.switchCamera),
                  _RoundButton(icon: c.speakerOn ? Icons.volume_up : Icons.volume_down, color: c.speakerOn ? Colors.white : Colors.white24, iconColor: c.speakerOn ? Colors.black : Colors.white, label: 'Altavoz', onTap: c.toggleSpeaker),
                  _RoundButton(icon: Icons.call_end, color: K.danger, label: 'Colgar', onTap: c.hangUp),
                ]),
              const SizedBox(height: 36),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.color, required this.label, required this.onTap, this.iconColor = Colors.white});
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 64, height: 64, child: Icon(icon, color: iconColor, size: 28))),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.white70)),
      ]);
}
