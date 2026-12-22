import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'api.dart';
import 'realtime.dart';

enum CallPhase { idle, outgoing, incoming, connecting, active, ended }

class CallPeer {
  final String id, name, color;
  const CallPeer(this.id, this.name, this.color);
}

/// Llamadas y videollamadas 1 a 1 con WebRTC.
/// El servidor KIVORA solo reenvía la señalización (SDP e ICE); el audio y el vídeo van
/// de dispositivo a dispositivo (o por un TURN) cifrados con DTLS-SRTP, como exige WebRTC.
class CallController extends ChangeNotifier {
  final ApiClient api;
  final Realtime rt;
  CallController(this.api, this.rt) {
    _sub = rt.events.listen(_onEvent);
  }

  StreamSubscription? _sub;
  CallPhase phase = CallPhase.idle;
  String? callId, conversationId, endReason;
  bool video = false, micOn = true, camOn = true, speakerOn = false, frontCamera = true;
  CallPeer? peer;
  DateTime? connectedAt;
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();
  bool _renderersReady = false;
  RTCPeerConnection? _pc;
  MediaStream? _local;
  final List<RTCIceCandidate> _pendingIce = [];
  bool _remoteSet = false;
  Timer? _resetTimer;

  /// Lo usa la app para abrir la pantalla de llamada al recibir una.
  void Function()? onIncoming;

  bool get busy => phase != CallPhase.idle && phase != CallPhase.ended;

  Future<void> _ensureRenderers() async {
    if (_renderersReady) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersReady = true;
  }

  Future<bool> _permissions(bool withVideo) async {
    final perms = [Permission.microphone, if (withVideo) Permission.camera];
    final res = await perms.request();
    return res.values.every((s) => s.isGranted || s.isLimited);
  }

  Future<void> _openMedia() async {
    await _ensureRenderers();
    _local = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true},
      'video': video ? {'facingMode': 'user', 'width': {'ideal': 1280}, 'height': {'ideal': 720}} : false,
    });
    localRenderer.srcObject = video ? _local : null;
    speakerOn = video;
    await Helper.setSpeakerphoneOn(speakerOn).catchError((_) {});
  }

  Future<void> _createPeer() async {
    final ice = await api.get('/v1/calls/ice-servers') as Map<String, dynamic>;
    final pc = await createPeerConnection({
      'iceServers': ice['iceServers'],
      'sdpSemantics': 'unified-plan',
    });
    _pc = pc;
    for (final t in _local!.getTracks()) {
      await pc.addTrack(t, _local!);
    }
    pc.onIceCandidate = (c) {
      if (c.candidate == null || callId == null) return;
      rt.send({'type': 'call.signal', 'callId': callId, 'data': {'candidate': {'candidate': c.candidate, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex}}});
    };
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) {
        remoteRenderer.srcObject = e.streams.first;
        notifyListeners();
      }
    };
    pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected && phase != CallPhase.active) {
        phase = CallPhase.active;
        connectedAt = DateTime.now();
        notifyListeners();
      } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        hangUp();
      }
    };
  }

  /// Inicia una llamada en un chat individual.
  Future<String?> start({required String conversationId, required bool video, required CallPeer peer}) async {
    if (busy) return 'Ya estás en una llamada';
    if (!await _permissions(video)) return video ? 'Necesitas dar permiso de cámara y micrófono' : 'Necesitas dar permiso de micrófono';
    _resetTimer?.cancel();
    this.conversationId = conversationId;
    this.video = video;
    this.peer = peer;
    micOn = true;
    camOn = video;
    endReason = null;
    callId = null;
    phase = CallPhase.outgoing;
    notifyListeners();
    try {
      await _openMedia();
    } catch (_) {
      await _cleanup('failed');
      return 'No se pudo acceder al micrófono o la cámara';
    }
    rt.send({'type': 'call.invite', 'conversationId': conversationId, 'media': video ? 'video' : 'audio'});
    return null;
  }

  Future<void> accept() async {
    if (phase != CallPhase.incoming || callId == null) return;
    if (!await _permissions(video)) {
      reject();
      return;
    }
    phase = CallPhase.connecting;
    notifyListeners();
    try {
      await _openMedia();
      await _createPeer();
      rt.send({'type': 'call.accept', 'callId': callId});
    } catch (_) {
      hangUp();
    }
  }

  void reject() {
    if (callId != null) rt.send({'type': 'call.reject', 'callId': callId});
    _cleanup('rejected');
  }

  void hangUp() {
    if (callId != null) rt.send({'type': 'call.end', 'callId': callId});
    _cleanup('hangup');
  }

  void toggleMic() {
    micOn = !micOn;
    for (final t in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = micOn;
    }
    notifyListeners();
  }

  void toggleCamera() {
    camOn = !camOn;
    for (final t in _local?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = camOn;
    }
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final tracks = _local?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    await Helper.switchCamera(tracks.first);
    frontCamera = !frontCamera;
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    speakerOn = !speakerOn;
    await Helper.setSpeakerphoneOn(speakerOn).catchError((_) {});
    notifyListeners();
  }

  Future<void> _onEvent(Map<String, dynamic> e) async {
    final type = e['type'] as String? ?? '';
    if (!type.startsWith('call.') && type != 'connection.lost' && type != 'error') return;
    switch (type) {
      case 'call.ringing':
        if (phase == CallPhase.outgoing && callId == null) {
          callId = e['call']['id'];
          notifyListeners();
        }
        break;
      case 'call.incoming':
        if (busy) return; // el servidor ya marca "ocupado" si hay otra llamada
        _resetTimer?.cancel();
        final c = e['call'] as Map<String, dynamic>;
        final from = (e['from'] as Map?) ?? {};
        callId = c['id'];
        conversationId = c['conversationId'];
        video = c['media'] == 'video';
        camOn = video;
        micOn = true;
        endReason = null;
        peer = CallPeer(from['id'] ?? '', from['displayName'] ?? 'KIVORA', from['avatarColor'] ?? '#8B5CF6');
        phase = CallPhase.incoming;
        notifyListeners();
        onIncoming?.call();
        break;
      case 'call.accepted':
        if (e['call']?['id'] != callId || phase != CallPhase.outgoing) return;
        phase = CallPhase.connecting;
        notifyListeners();
        try {
          await _createPeer();
          final offer = await _pc!.createOffer({});
          await _pc!.setLocalDescription(offer);
          rt.send({'type': 'call.signal', 'callId': callId, 'data': {'sdp': {'type': offer.type, 'sdp': offer.sdp}}});
        } catch (_) {
          hangUp();
        }
        break;
      case 'call.signal':
        if (e['callId'] != callId || _pc == null) return;
        final data = e['data'] as Map<String, dynamic>;
        if (data['sdp'] != null) {
          final sdp = data['sdp'] as Map<String, dynamic>;
          await _pc!.setRemoteDescription(RTCSessionDescription(sdp['sdp'], sdp['type']));
          _remoteSet = true;
          for (final c in _pendingIce) {
            await _pc!.addCandidate(c);
          }
          _pendingIce.clear();
          if (sdp['type'] == 'offer') {
            final answer = await _pc!.createAnswer({});
            await _pc!.setLocalDescription(answer);
            rt.send({'type': 'call.signal', 'callId': callId, 'data': {'sdp': {'type': answer.type, 'sdp': answer.sdp}}});
          }
        } else if (data['candidate'] != null) {
          final c = data['candidate'] as Map<String, dynamic>;
          final cand = RTCIceCandidate(c['candidate'], c['sdpMid'], (c['sdpMLineIndex'] as num?)?.toInt());
          if (_remoteSet) {
            await _pc!.addCandidate(cand);
          } else {
            _pendingIce.add(cand);
          }
        }
        break;
      case 'call.ended':
        // "ocupado" llega antes de conocer el id de la llamada saliente
        final pendingOutgoing = phase == CallPhase.outgoing && callId == null;
        if (e['callId'] != callId && !pendingOutgoing) return;
        await _cleanup(e['reason'] as String? ?? 'hangup');
        break;
      case 'connection.lost':
        if (busy) await _cleanup('disconnected');
        break;
      case 'error':
        if (phase == CallPhase.outgoing && callId == null && (e['ref'] == 'call.invite')) {
          await _cleanup(e['message'] as String? ?? 'failed');
        }
        break;
    }
  }

  Future<void> _cleanup(String reason) async {
    if (phase == CallPhase.idle || phase == CallPhase.ended) return;
    endReason = reason;
    phase = CallPhase.ended;
    notifyListeners();
    try {
      for (final t in _local?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _local?.dispose();
      await _pc?.close();
    } catch (_) {}
    _local = null;
    _pc = null;
    _pendingIce.clear();
    _remoteSet = false;
    if (_renderersReady) {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    }
    await Helper.setSpeakerphoneOn(false).catchError((_) {});
    _resetTimer = Timer(const Duration(seconds: 2), () {
      phase = CallPhase.idle;
      callId = null;
      connectedAt = null;
      notifyListeners();
    });
  }

  String get endLabel {
    switch (endReason) {
      case 'rejected':
        return 'Llamada rechazada';
      case 'missed':
        return 'Sin respuesta';
      case 'busy':
        return 'Ocupado';
      case 'cancelled':
        return 'Llamada cancelada';
      case 'disconnected':
      case 'failed':
        return 'Se perdió la conexión';
      case 'answered_elsewhere':
        return 'Contestada en otro dispositivo';
      case 'hangup':
      case null:
        return 'Llamada finalizada';
      default:
        return endReason!;
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _resetTimer?.cancel();
    if (_renderersReady) {
      localRenderer.dispose();
      remoteRenderer.dispose();
    }
    super.dispose();
  }
}
