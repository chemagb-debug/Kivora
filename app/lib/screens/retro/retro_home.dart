import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../ui/widgets.dart' show showError, showInfo;
import 'retro_ui.dart';
import 'retro_room_screen.dart';
import 'create_room_screen.dart';

class RetroHome extends StatefulWidget {
  const RetroHome({super.key});
  @override
  State<RetroHome> createState() => _RetroHomeState();
}

class _RetroHomeState extends State<RetroHome> {
  Map<String, dynamic>? _me;
  Map<String, dynamic>? _age;
  List<RetroRoom>? _rooms;
  String? _category;
  final _search = TextEditingController();
  bool _busy = false, _mine = false;
  String? _loadError;

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await _s.api.get('/v1/retro/me');
      Map<String, dynamic>? age;
      if (me['eligible'] != true && me['declaredAdult'] == true) age = await _s.api.get('/v1/age-verification');
      if (!mounted) return;
      setState(() { _me = me; _age = age; _loadError = null; });
      if (me['eligible'] == true && me['profile'] != null) _loadRooms();
    } catch (e) {
      if (mounted) setState(() => _loadError = e.toString());
    }
  }

  Future<void> _loadRooms() async {
    try {
      final r = await _s.api.get('/v1/retro/rooms', query: {
        if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
        if (_category != null) 'category': _category!,
        if (_mine) 'mine': 'true',
      });
      if (mounted) setState(() => _rooms = (r['rooms'] as List).map((e) => RetroRoom.fromJson(e)).toList());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    try {
      final r = await _s.api.post('/v1/age-verification/start');
      if (r['warning'] != null && mounted) showInfo(context, r['warning']);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRoom(RetroRoom room, {String? inviteCode}) async {
    String? password;
    if (room.hasPassword && !room.isMod && inviteCode == null) {
      final c = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          child: RetroWindow(
            title: 'Contraseña requerida',
            onClose: () => Navigator.pop(ctx, false),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('La sala "${room.name}" está protegida.', style: R.text),
              const SizedBox(height: 10),
              RetroField(controller: c, obscure: true, hint: 'contraseña', onSubmitted: (_) => Navigator.pop(ctx, true)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [RetroButton(label: 'Aceptar', onPressed: () => Navigator.pop(ctx, true))]),
            ]),
          ),
        ),
      );
      if (ok != true) return;
      password = c.text;
    }
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => RetroRoomScreen(room: room, password: password, inviteCode: inviteCode)));
    _loadRooms();
  }

  Future<void> _joinByCode() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: RetroWindow(
          title: 'Unirse con invitación',
          onClose: () => Navigator.pop(ctx, false),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Escribe el código que te han pasado:', style: R.text),
            const SizedBox(height: 10),
            RetroField(controller: c, hint: 'código', onSubmitted: (_) => Navigator.pop(ctx, true)),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [RetroButton(label: 'Entrar', onPressed: () => Navigator.pop(ctx, true))]),
          ]),
        ),
      ),
    );
    if (ok != true || c.text.trim().isEmpty) return;
    try {
      final r = await _s.api.post('/v1/retro/rooms/join-by-invite', {'code': c.text.trim()});
      _openRoom(RetroRoom.fromJson(r['room']), inviteCode: c.text.trim());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: R.desktop,
      body: SafeArea(
        bottom: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 0), child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_loadError != null) {
      return Center(
        child: RetroWindow(
          title: 'Error de conexión',
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_loadError!, style: R.text),
            const SizedBox(height: 12),
            RetroButton(label: 'Reintentar', onPressed: _load),
          ]),
        ),
      );
    }
    final me = _me;
    if (me == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (me['declaredAdult'] != true) return _adultsOnly();
    if (me['ageVerified'] != true) return _ageGate();
    if (me['profile'] == null) return NickSetup(initial: null, onDone: _load);
    return _roomList(me['profile']);
  }

  Widget _banner() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: bevel(),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.terminal, size: 16),
              const SizedBox(width: 6),
              Text('KIVORA RETRO', style: R.text.copyWith(fontWeight: FontWeight.bold)),
            ]),
          ),
          const Spacer(),
          Text('chat 99 · +18', style: R.text.copyWith(color: Colors.white)),
        ]),
      );

  Widget _adultsOnly() => Column(children: [
        _banner(),
        RetroWindow(
          title: 'Acceso restringido',
          child: Text(
            'KIVORA RETRO es exclusivamente para mayores de 18 años.\n\nSegún la fecha de nacimiento de tu cuenta no puedes acceder a estas salas. Puedes seguir usando PRIVATE y WORLD.',
            style: R.text,
          ),
        ),
      ]);

  Widget _ageGate() {
    final age = _age ?? {};
    final provider = age['provider'] ?? _me?['ageVerificationProvider'];
    final pending = age['pendingRequest'] != null;
    final rejected = age['lastStatus'] == 'rejected';
    String explain;
    if (provider == 'none') {
      explain = 'Este servidor todavía no tiene configurado un sistema de verificación de edad, así que RETRO está cerrado.';
    } else if (pending) {
      explain = 'Tu solicitud está pendiente de revisión por el equipo de moderación. Te avisaremos cuando esté aprobada.';
    } else if (rejected) {
      explain = 'Tu última solicitud fue rechazada. Puedes volver a solicitarla.';
    } else {
      explain = provider == 'dev'
          ? 'Servidor en MODO PRUEBAS: la verificación se aprueba automáticamente. En producción se usará un proveedor real.'
          : 'Un moderador revisará tu solicitud. Solo se comprueba que eres mayor de edad; los demás usuarios nunca verán tus datos.';
    }
    return ListView(children: [
      _banner(),
      RetroWindow(
        title: 'Verificación de mayoría de edad',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Las salas RETRO son solo para adultos. No basta con pulsar "Tengo 18 años": necesitamos comprobarlo una vez.', style: R.text),
          const SizedBox(height: 10),
          Container(padding: const EdgeInsets.all(8), decoration: sunken(), child: Text(explain, style: R.text)),
          const SizedBox(height: 10),
          Text('• Solo guardamos el resultado (sí/no) y la fecha.\n• Tu nick no se vincula públicamente con tu cuenta.\n• Los mensajes de las salas se borran a los pocos días.', style: R.text.copyWith(fontSize: 13)),
          const SizedBox(height: 14),
          if (provider != 'none' && !pending)
            RetroButton(label: _busy ? 'Enviando…' : 'Verificar mi edad', icon: Icons.verified_user_outlined, expand: true, onPressed: _busy ? null : _verify),
          if (pending) RetroButton(label: 'Comprobar estado', icon: Icons.refresh, expand: true, onPressed: _load),
        ]),
      ),
    ]);
  }

  Widget _roomList(Map<String, dynamic> profile) {
    final rooms = _rooms;
    return Column(children: [
      _banner(),
      Expanded(
        child: RetroWindow(
          title: 'Lista de salas - conectado como ${profile['nick']}',
          padding: const EdgeInsets.all(6),
          titleActions: [RetroTitleIcon(icon: Icons.refresh, tooltip: 'Actualizar', onTap: _loadRooms)],
          child: Column(children: [
            Row(children: [
              Expanded(child: RetroField(controller: _search, hint: 'buscar sala…', onSubmitted: (_) => _loadRooms())),
              const SizedBox(width: 6),
              RetroButton(label: 'Buscar', onPressed: _loadRooms),
            ]),
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                _catChip('Todas', _category == null && !_mine, () { setState(() { _category = null; _mine = false; }); _loadRooms(); }),
                _catChip('Mis salas', _mine, () { setState(() { _mine = true; _category = null; }); _loadRooms(); }),
                for (final e in retroCategoryLabels.entries) _catChip(e.value, _category == e.key, () { setState(() { _category = e.key; _mine = false; }); _loadRooms(); }),
              ]),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Container(
                decoration: sunken(color: Colors.white),
                child: rooms == null
                    ? const Center(child: CircularProgressIndicator(color: R.navy))
                    : rooms.isEmpty
                        ? Center(child: Text('No hay salas', style: R.text))
                        : RefreshIndicator(
                            onRefresh: _loadRooms,
                            child: ListView.separated(
                              itemCount: rooms.length,
                              separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFDDDDDD)),
                              itemBuilder: (_, i) => _roomRow(rooms[i]),
                            ),
                          ),
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: RetroButton(label: 'Crear sala', icon: Icons.add, expand: true, onPressed: () async {
                final room = await Navigator.push<RetroRoom>(context, MaterialPageRoute(builder: (_) => const CreateRoomScreen()));
                if (room != null) {
                  _loadRooms();
                  _openRoom(room);
                }
              })),
              const SizedBox(width: 6),
              Expanded(child: RetroButton(label: 'Código', icon: Icons.vpn_key_outlined, expand: true, onPressed: _joinByCode)),
              const SizedBox(width: 6),
              RetroButton(label: 'Nick', icon: Icons.badge_outlined, onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
                  backgroundColor: R.desktop,
                  body: SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: NickSetup(initial: profile, onDone: () => Navigator.pop(context)))),
                )));
                _load();
              }),
            ]),
            const SizedBox(height: 4),
          ]),
        ),
      ),
      const SizedBox(height: 10),
    ]);
  }

  Widget _catChip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: bevel(pressed: selected, color: selected ? const Color(0xFFDADADA) : R.window),
            child: Text(label, style: R.text.copyWith(fontSize: 12, fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
          ),
        ),
      );

  Widget _roomRow(RetroRoom r) {
    final full = r.online >= r.capacity;
    return InkWell(
      onTap: () => _openRoom(r),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(children: [
          Icon(r.isPrivate ? Icons.lock : (r.hasPassword ? Icons.key : Icons.tag), size: 18, color: r.isOfficial ? R.navy : Colors.black54),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(r.name, overflow: TextOverflow.ellipsis, style: R.text.copyWith(fontWeight: FontWeight.bold, color: r.isOfficial ? R.navy : Colors.black))),
                if (r.isOfficial) Text(' ★', style: R.text.copyWith(color: const Color(0xFFB8860B))),
                if (r.isOwner) Text(' [tuya]', style: R.text.copyWith(fontSize: 11, color: Colors.green.shade800)),
                if (r.expiresAt != null) Text(' ⏳', style: R.text.copyWith(fontSize: 12)),
              ]),
              if (r.description.isNotEmpty)
                Text(r.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: R.text.copyWith(fontSize: 12, color: Colors.black54)),
            ]),
          ),
          const SizedBox(width: 6),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${r.online}/${r.capacity}', style: R.text.copyWith(fontSize: 12, color: full ? Colors.red : (r.online > 0 ? Colors.green.shade800 : Colors.black54), fontWeight: FontWeight.bold)),
            Text(r.language.toUpperCase(), style: R.text.copyWith(fontSize: 11, color: Colors.black45)),
          ]),
        ]),
      ),
    );
  }
}

/// Elegir nick y color.
class NickSetup extends StatefulWidget {
  final Map<String, dynamic>? initial;
  final VoidCallback onDone;
  const NickSetup({super.key, required this.initial, required this.onDone});
  @override
  State<NickSetup> createState() => _NickSetupState();
}

class _NickSetupState extends State<NickSetup> {
  late final _nick = TextEditingController(text: widget.initial?['nick'] ?? '');
  late String _color = widget.initial?['color'] ?? retroNickColors.first;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await context.read<Session>().api.put('/v1/retro/me', {'nick': _nick.text.trim(), 'color': _color});
      widget.onDone();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(children: [
      RetroWindow(
        title: widget.initial == null ? 'Bienvenido a KIVORA RETRO' : 'Cambiar nick',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.initial == null)
            Text('Elige un nick. Es lo único que verán los demás: ni tu nombre, ni tu foto, ni tu ID de KIVORA.', style: R.text),
          const SizedBox(height: 12),
          Text('Nick:', style: R.text.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          RetroField(controller: _nick, hint: 'p. ej. Neo_99', maxLength: 16, onChanged: (_) => setState(() {})),
          const SizedBox(height: 4),
          Text('2-16 caracteres: letras, números y _ - [ ] ^ |', style: R.text.copyWith(fontSize: 11, color: Colors.black54)),
          const SizedBox(height: 12),
          Text('Color del nick:', style: R.text.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in retroNickColors)
              GestureDetector(
                onTap: () => setState(() => _color = c),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: bevel(pressed: _color == c, color: parseHex(c)),
                  child: _color == c ? const Icon(Icons.check, size: 18, color: Colors.black) : null,
                ),
              ),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            color: R.screen,
            child: Text.rich(TextSpan(style: R.textScreen, children: [
              const TextSpan(text: '[21:37] ', style: TextStyle(color: Colors.white38)),
              TextSpan(text: '<${_nick.text.isEmpty ? 'tu_nick' : _nick.text}> ', style: TextStyle(color: parseHex(_color), fontWeight: FontWeight.bold)),
              const TextSpan(text: 'hola a todos!! :)'),
            ])),
          ),
          const SizedBox(height: 14),
          RetroButton(label: _busy ? 'Guardando…' : 'Entrar al chat', icon: Icons.login, expand: true, onPressed: _busy ? null : _save),
        ]),
      ),
    ]);
  }
}
