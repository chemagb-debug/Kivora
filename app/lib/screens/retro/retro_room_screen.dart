import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../core/session.dart';
import '../../ui/widgets.dart' show showError, showInfo;
import 'retro_ui.dart';

class RetroRoomScreen extends StatefulWidget {
  final RetroRoom room;
  final String? password, inviteCode;
  const RetroRoomScreen({super.key, required this.room, this.password, this.inviteCode});
  @override
  State<RetroRoomScreen> createState() => _RetroRoomScreenState();
}

class _RetroRoomScreenState extends State<RetroRoomScreen> {
  final List<RetroMessage> _lines = [];
  List<RetroUser> _users = [];
  Map<String, dynamic>? _roomInfo;
  Map<String, dynamic>? _you;
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _scaffold = GlobalKey<ScaffoldState>();
  StreamSubscription? _sub, _stateSub;
  RetroMessage? _replyTo;
  bool _joined = false, _closed = false, _showEmoticons = false;
  String? _fatal;
  DateTime? _mutedUntil;

  Session get _s => context.read<Session>();
  String get _roomId => widget.room.id;
  bool get _isMod => _you?['isMod'] == true;

  @override
  void initState() {
    super.initState();
    _sub = _s.realtime.events.listen(_onEvent);
    _stateSub = _s.realtime.states.listen((st) {
      if (st == RtState.disconnected && _joined && mounted) {
        setState(() { _joined = false; _lines.add(RetroMessage.local('*** Conexión perdida. Reconectando…', color: '#FF5252')); });
      }
    });
    _join();
  }

  void _join() {
    _s.realtime.send({'type': 'retro.join', 'roomId': _roomId, if (widget.password != null) 'password': widget.password, if (widget.inviteCode != null) 'inviteCode': widget.inviteCode});
  }

  @override
  void dispose() {
    if (!_closed) _s.realtime.send({'type': 'retro.leave', 'roomId': _roomId});
    _sub?.cancel();
    _stateSub?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    });
  }

  void _onEvent(Map<String, dynamic> e) {
    final type = e['type'] as String?;
    if (type == 'ready') {
      _join(); // reconexión
      return;
    }
    if (type == 'error') {
      final code = e['code'];
      final ref = e['ref'];
      if (ref == 'retro.join' || ['kicked', 'invite_required', 'wrong_password', 'room_full', 'age_verification_required', 'nick_required'].contains(code)) {
        if (!_joined) setState(() => _fatal = e['message']);
        return;
      }
      if (ref == 'retro.say' || ref == 'retro.mod' || code == 'flood' || code == 'muted') {
        setState(() => _lines.insert(0, RetroMessage.local('*** ${e['message']}', color: '#FFCC33')));
      }
      return;
    }
    final evRoom = e['roomId'] ?? (e['room'] is Map ? e['room']['id'] : null);
    if (evRoom != _roomId) return;
    switch (type) {
      case 'retro.joined':
        final history = (e['history'] as List).map((m) => RetroMessage.fromJson(m)).toList();
        setState(() {
          _joined = true;
          _fatal = null;
          _roomInfo = e['room'];
          _you = e['you'];
          _mutedUntil = parseDate(_you?['mutedUntil']);
          _users = (e['users'] as List).map((u) => RetroUser.fromJson(u)).toList();
          _lines
            ..clear()
            ..addAll(history.reversed)
            ..insert(0, RetroMessage.local('*** Has entrado en ${_roomInfo?['name']} como ${_you?['nick']}'));
          if ((_roomInfo?['rules'] ?? '').toString().isNotEmpty) {
            _lines.insert(0, RetroMessage.local('*** Normas: ${_roomInfo?['rules']}', color: '#4FC3FF'));
          }
        });
        break;
      case 'retro.message':
        setState(() => _lines.insert(0, RetroMessage.fromJson(e['message'])));
        _scrollDown();
        break;
      case 'retro.presence':
        final u = RetroUser.fromJson(e['user']);
        setState(() {
          if (e['action'] == 'join') {
            if (!_users.any((x) => x.uid == u.uid)) _users.add(u);
            if (u.uid != _you?['uid']) _lines.insert(0, RetroMessage.local('→ ${u.nick} ha entrado en la sala', color: '#33FF66'));
          } else {
            _users.removeWhere((x) => x.uid == u.uid);
            _lines.insert(0, RetroMessage.local('← ${u.nick} ha salido de la sala', color: '#808080'));
          }
          _users.sort((a, b) => (b.isMod ? 1 : 0) - (a.isMod ? 1 : 0) != 0 ? (b.isMod ? 1 : 0) - (a.isMod ? 1 : 0) : a.nick.toLowerCase().compareTo(b.nick.toLowerCase()));
        });
        break;
      case 'retro.users':
        setState(() {
          _users = (e['users'] as List).map((u) => RetroUser.fromJson(u)).toList();
          final me = _users.where((u) => u.uid == _you?['uid']).firstOrNull;
          if (me != null && _you != null) _you = {..._you!, 'isMod': me.isMod};
        });
        break;
      case 'retro.sanction':
        final kind = e['kind'];
        if (kind == 'kick') {
          _closed = true;
          setState(() => _fatal = 'Un moderador te ha expulsado de la sala temporalmente.${(e['reason'] ?? '').toString().isNotEmpty ? ' Motivo: ${e['reason']}' : ''}');
        } else if (kind == 'mute') {
          setState(() {
            _mutedUntil = parseDate(e['until']);
            _lines.insert(0, RetroMessage.local('*** Te han silenciado temporalmente.', color: '#FFCC33'));
          });
        } else if (kind == 'unmute') {
          setState(() => _mutedUntil = null);
        }
        break;
      case 'retro.closed':
        _closed = true;
        setState(() => _fatal = e['reason'] ?? 'La sala se ha cerrado');
        break;
    }
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    if (!_joined) return showInfo(context, 'Conectando con la sala…');
    _s.realtime.send({'type': 'retro.say', 'roomId': _roomId, 'body': text, if (_replyTo != null && !_replyTo!.id.startsWith('local')) 'replyToId': _replyTo!.id});
    _input.clear();
    setState(() { _replyTo = null; _showEmoticons = false; });
  }

  void _mod(RetroUser u, String action, {int? minutes}) {
    _s.realtime.send({'type': 'retro.mod', 'roomId': _roomId, 'action': action, 'targetUid': u.uid, if (minutes != null) 'minutes': minutes});
  }

  Future<void> _report({String? messageId, String? uid, required String nick}) async {
    const reasons = {
      'acoso': 'Acoso', 'amenazas': 'Amenazas', 'spam': 'Spam', 'estafa': 'Estafa', 'menor': 'Posible menor de edad',
      'contenido_ilegal': 'Contenido ilegal', 'datos_personales': 'Difunde datos personales', 'otro': 'Otro',
    };
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: RetroWindow(
          title: 'Denunciar a $nick',
          onClose: () => Navigator.pop(ctx),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Motivo:', style: R.text),
            const SizedBox(height: 6),
            for (final r in reasons.entries)
              Padding(padding: const EdgeInsets.only(bottom: 4), child: RetroButton(label: r.value, expand: true, onPressed: () => Navigator.pop(ctx, r.key))),
          ]),
        ),
      ),
    );
    if (reason == null) return;
    try {
      await _s.api.post('/v1/retro/reports', {'roomId': _roomId, if (messageId != null) 'messageId': messageId, if (uid != null) 'uid': uid, 'reason': reason});
      if (mounted) showInfo(context, 'Denuncia enviada. Gracias por ayudar a mantener el chat sano.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _block(String uid, String nick) async {
    try {
      await _s.api.post('/v1/retro/blocks', {'uid': uid});
      setState(() {
        _lines.removeWhere((l) => l.uid == uid);
        _lines.insert(0, RetroMessage.local('*** Has bloqueado a $nick. No verás sus mensajes.', color: '#FFCC33'));
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _userMenu(RetroUser u) {
    final isMe = u.uid == _you?['uid'];
    showModalBottomSheet(
      context: context,
      backgroundColor: R.window,
      showDragHandle: false,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: RetroWindow(
            title: '${u.isMod ? '@' : ''}${u.nick}',
            onClose: () => Navigator.pop(ctx),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!isMe) ...[
                _menuBtn(ctx, 'Mencionar', Icons.alternate_email, () { _input.text = '${u.nick}: ${_input.text}'; _focus.requestFocus(); }),
                _menuBtn(ctx, 'Bloquear', Icons.block, () => _block(u.uid, u.nick)),
                _menuBtn(ctx, 'Denunciar', Icons.flag_outlined, () => _report(uid: u.uid, nick: u.nick)),
              ],
              if (_isMod && !isMe) ...[
                const Divider(color: R.dark),
                Text('Moderación', style: R.text.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                _menuBtn(ctx, 'Silenciar 5 min', Icons.volume_off_outlined, () => _mod(u, 'mute', minutes: 5)),
                _menuBtn(ctx, 'Quitar silencio', Icons.volume_up_outlined, () => _mod(u, 'unmute')),
                _menuBtn(ctx, 'Expulsar 10 min', Icons.logout, () => _mod(u, 'kick', minutes: 10)),
                _menuBtn(ctx, 'Expulsar 24 h', Icons.gavel, () => _mod(u, 'kick', minutes: 1440)),
                if (widget.room.isOwner)
                  _menuBtn(ctx, u.isMod ? 'Quitar moderador' : 'Hacer moderador', Icons.shield_outlined, () => _mod(u, u.isMod ? 'deop' : 'op')),
              ],
              if (isMe) Text('Este eres tú.', style: R.text),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _menuBtn(BuildContext ctx, String label, IconData icon, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: RetroButton(label: label, icon: icon, expand: true, onPressed: () { Navigator.pop(ctx); f(); }),
      );

  void _lineMenu(RetroMessage m) {
    if (m.kind == 'event' || m.kind == 'system') return;
    final isMe = m.uid == _you?['uid'];
    showModalBottomSheet(
      context: context,
      backgroundColor: R.window,
      showDragHandle: false,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: RetroWindow(
            title: 'Mensaje de ${m.nick}',
            onClose: () => Navigator.pop(ctx),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _menuBtn(ctx, 'Responder', Icons.reply, () { setState(() => _replyTo = m); _focus.requestFocus(); }),
              _menuBtn(ctx, 'Copiar', Icons.copy, () => Clipboard.setData(ClipboardData(text: m.body))),
              if (!isMe && m.uid != null) _menuBtn(ctx, 'Bloquear a ${m.nick}', Icons.block, () => _block(m.uid!, m.nick)),
              if (!isMe) _menuBtn(ctx, 'Denunciar mensaje', Icons.flag_outlined, () => _report(messageId: m.id, nick: m.nick)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = '#${widget.room.name} [${_users.length}/${_roomInfo?['capacity'] ?? widget.room.capacity}]';
    return Scaffold(
      key: _scaffold,
      backgroundColor: R.desktop,
      endDrawer: _usersDrawer(),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: RetroWindow(
            title: title,
            padding: const EdgeInsets.all(4),
            onClose: () => Navigator.pop(context),
            titleActions: [
              if (_isMod && _roomInfo?['inviteCode'] != null)
                RetroTitleIcon(icon: Icons.vpn_key_outlined, tooltip: 'Código de invitación', onTap: () {
                  Clipboard.setData(ClipboardData(text: _roomInfo!['inviteCode']));
                  showInfo(context, 'Código de invitación copiado: ${_roomInfo!['inviteCode']}');
                }),
              RetroTitleIcon(icon: Icons.people, tooltip: 'Usuarios', onTap: () => _scaffold.currentState?.openEndDrawer()),
            ],
            child: _fatal != null ? _fatalView() : _chat(),
          ),
        ),
      ),
    );
  }

  Widget _fatalView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.red),
            const SizedBox(height: 10),
            Text(_fatal!, textAlign: TextAlign.center, style: R.text),
            const SizedBox(height: 16),
            RetroButton(label: 'Volver a la lista', onPressed: () => Navigator.pop(context)),
          ]),
        ),
      );

  Widget _chat() {
    final muted = _mutedUntil != null && _mutedUntil!.isAfter(DateTime.now());
    return Column(children: [
      // Tema de la sala
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: sunken(color: const Color(0xFFFFFFE1)),
        child: Text(
          _roomInfo?['description']?.toString().isNotEmpty == true ? 'Tema: ${_roomInfo!['description']}' : 'Tema: ${widget.room.description}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: R.text.copyWith(fontSize: 12),
        ),
      ),
      const SizedBox(height: 4),
      Expanded(
        child: Container(
          decoration: sunken(color: R.screen),
          child: Stack(children: [
            Positioned.fill(
              child: !_joined && _lines.isEmpty
                  ? Center(child: Text('Conectando con la sala…', style: R.textScreen.copyWith(color: R.green)))
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                      itemCount: _lines.length,
                      itemBuilder: (_, i) => GestureDetector(onLongPress: () => _lineMenu(_lines[i]), child: _line(_lines[i])),
                    ),
            ),
            const Positioned.fill(child: Scanlines()),
          ]),
        ),
      ),
      if (_showEmoticons)
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(4),
          decoration: sunken(color: R.window),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final e in retroEmoticons)
              GestureDetector(
                onTap: () {
                  final t = _input.text;
                  _input.text = '${t.isEmpty || t.endsWith(' ') ? t : '$t '}$e ';
                  _input.selection = TextSelection.collapsed(offset: _input.text.length);
                },
                child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), decoration: bevel(), child: Text(e, style: R.text)),
              ),
          ]),
        ),
      if (_replyTo != null)
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.only(left: 6),
          decoration: sunken(color: const Color(0xFFE8E8E8)),
          child: Row(children: [
            Expanded(child: Text('Respondiendo a <${_replyTo!.nick}> ${_replyTo!.body}', maxLines: 1, overflow: TextOverflow.ellipsis, style: R.text.copyWith(fontSize: 12))),
            IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 16, color: Colors.black), onPressed: () => setState(() => _replyTo = null)),
          ]),
        ),
      const SizedBox(height: 4),
      Row(children: [
        GestureDetector(
          onTap: () => setState(() => _showEmoticons = !_showEmoticons),
          child: Container(width: 40, height: 40, decoration: bevel(pressed: _showEmoticons), alignment: Alignment.center, child: Text(':)', style: R.text.copyWith(fontWeight: FontWeight.bold))),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: RetroField(
            controller: _input,
            focusNode: _focus,
            maxLength: 500,
            hint: muted ? 'Estás silenciado…' : (_joined ? 'Escribe aquí… (/me para acciones)' : 'Conectando…'),
            onSubmitted: (_) => _send(),
          ),
        ),
        const SizedBox(width: 4),
        RetroButton(label: 'Enviar', onPressed: _joined && !muted ? _send : null),
      ]),
    ]);
  }

  Widget _line(RetroMessage m) {
    final t = m.createdAt;
    final ts = '[${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}] ';
    final tsSpan = TextSpan(text: ts, style: const TextStyle(color: Colors.white30, fontSize: 12));
    if (m.kind == 'event' || m.kind == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Text.rich(TextSpan(style: R.textScreen.copyWith(fontSize: 13), children: [
          tsSpan,
          TextSpan(text: m.kind == 'system' ? '*** ${m.body}' : m.body, style: TextStyle(color: parseHex(m.color, R.green), fontStyle: FontStyle.italic)),
        ])),
      );
    }
    final nickColor = parseHex(m.color, Colors.white);
    final mention = _you != null && m.body.toLowerCase().contains((_you!['nick'] as String).toLowerCase()) && m.uid != _you!['uid'];
    return Container(
      color: mention ? const Color(0x33FFCC33) : null,
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (m.replyNick != null)
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Text('↳ <${m.replyNick}> ${m.replyBody}', maxLines: 1, overflow: TextOverflow.ellipsis, style: R.textScreen.copyWith(fontSize: 11, color: Colors.white38)),
          ),
        Text.rich(TextSpan(style: R.textScreen, children: [
          tsSpan,
          if (m.kind == 'action') ...[
            TextSpan(text: '* ${m.nick} ', style: TextStyle(color: nickColor, fontWeight: FontWeight.bold, fontStyle: FontStyle.italic)),
            TextSpan(text: m.body, style: TextStyle(color: nickColor, fontStyle: FontStyle.italic)),
          ] else ...[
            TextSpan(text: '<${m.nick}> ', style: TextStyle(color: nickColor, fontWeight: FontWeight.bold)),
            TextSpan(text: m.body),
          ],
        ])),
      ]),
    );
  }

  Widget _usersDrawer() => Drawer(
        backgroundColor: R.window,
        width: 240,
        shape: const RoundedRectangleBorder(),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: RetroWindow(
              title: 'Conectados (${_users.length})',
              padding: const EdgeInsets.all(4),
              child: Container(
                decoration: sunken(),
                child: ListView(children: [
                  for (final u in _users)
                    InkWell(
                      onTap: () { Navigator.pop(context); _userMenu(u); },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Row(children: [
                          Text(u.isMod ? '@' : ' ', style: R.text.copyWith(color: Colors.green.shade800, fontWeight: FontWeight.bold)),
                          Container(width: 10, height: 10, margin: const EdgeInsets.symmetric(horizontal: 6), decoration: BoxDecoration(color: parseHex(u.color), border: Border.all(color: Colors.black26))),
                          Expanded(child: Text(u.nick, overflow: TextOverflow.ellipsis, style: R.text.copyWith(fontWeight: u.uid == _you?['uid'] ? FontWeight.bold : FontWeight.normal))),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      );
}
