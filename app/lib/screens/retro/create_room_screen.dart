import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../ui/widgets.dart' show showError, showInfo;
import 'retro_ui.dart';

class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key});
  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _rules = TextEditingController();
  final _password = TextEditingController();
  String _category = 'general', _language = 'es';
  bool _private = false, _busy = false;
  double _capacity = 50;
  int? _duration; // horas; null = permanente

  static const _durations = <int?, String>{null: 'Permanente', 1: '1 hora', 6: '6 horas', 24: '24 horas', 168: '7 días'};

  Future<void> _create() async {
    if (_name.text.trim().length < 3) return showInfo(context, 'El nombre debe tener al menos 3 caracteres');
    if (_password.text.isNotEmpty && _password.text.length < 4) return showInfo(context, 'La contraseña debe tener al menos 4 caracteres');
    setState(() => _busy = true);
    try {
      final r = await context.read<Session>().api.post('/v1/retro/rooms', {
        'name': _name.text.trim(),
        'description': _desc.text.trim(),
        'category': _category,
        'language': _language,
        'isPrivate': _private,
        if (_password.text.isNotEmpty) 'password': _password.text,
        'capacity': _capacity.round(),
        'rules': _rules.text.trim(),
        'durationHours': _duration,
      });
      final room = RetroRoom.fromJson(r['room']);
      if (mounted) {
        if (room.isPrivate) showInfo(context, 'Sala privada creada. Código de invitación: ${room.inviteCode}');
        Navigator.pop(context, room);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(t, style: R.text.copyWith(fontWeight: FontWeight.bold)));

  Widget _dropdown<T>(T value, Map<T, String> items, ValueChanged<T> onChanged) => Container(
        decoration: sunken(),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          underline: const SizedBox(),
          dropdownColor: Colors.white,
          style: R.text,
          iconEnabledColor: Colors.black,
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, style: R.text))],
          onChanged: (v) => onChanged(v as T),
        ),
      );

  Widget _check(String label, bool value, ValueChanged<bool> onChanged) => GestureDetector(
        onTap: () => onChanged(!value),
        child: Row(children: [
          Container(width: 20, height: 20, decoration: sunken(), child: value ? const Icon(Icons.check, size: 16, color: Colors.black) : null),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: R.text)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: R.desktop,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: RetroWindow(
            title: 'Crear nueva sala',
            onClose: () => Navigator.pop(context),
            child: ListView(children: [
              _label('Nombre de la sala'),
              RetroField(controller: _name, hint: 'p. ej. Los del 99', maxLength: 40),
              _label('Descripción / tema'),
              RetroField(controller: _desc, hint: 'de qué se habla aquí', maxLength: 200, maxLines: 2),
              _label('Categoría'),
              _dropdown<String>(_category, retroCategoryLabels, (v) => setState(() => _category = v)),
              _label('Idioma'),
              _dropdown<String>(_language, retroLanguageLabels, (v) => setState(() => _language = v)),
              _label('Duración'),
              _dropdown<int?>(_duration, _durations, (v) => setState(() => _duration = v)),
              _label('Aforo máximo: ${_capacity.round()} personas'),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(activeTrackColor: R.navy, thumbColor: R.window, inactiveTrackColor: R.dark),
                child: Slider(value: _capacity, min: 2, max: 500, divisions: 498, onChanged: (v) => setState(() => _capacity = v)),
              ),
              _label('Acceso'),
              _check('Sala privada (solo con código de invitación o contraseña)', _private, (v) => setState(() => _private = v)),
              _label('Contraseña (opcional)'),
              RetroField(controller: _password, hint: 'dejar vacío para no usar', obscure: true, maxLength: 64),
              _label('Normas de la sala'),
              RetroField(controller: _rules, hint: 'p. ej. Nada de spam. Respeto.', maxLength: 1000, maxLines: 3),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: sunken(color: const Color(0xFFFFFFE1)),
                child: Text(
                  'Serás el moderador principal: podrás silenciar, expulsar y nombrar moderadores. Las normas generales de KIVORA (sin acoso, amenazas, estafas ni contenido ilegal) se aplican siempre.',
                  style: R.text.copyWith(fontSize: 12),
                ),
              ),
              const SizedBox(height: 14),
              RetroButton(label: _busy ? 'Creando…' : 'Crear sala', icon: Icons.add, expand: true, onPressed: _busy ? null : _create),
              const SizedBox(height: 10),
            ]),
          ),
        ),
      ),
    );
  }
}
