import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';
import 'server_settings.dart';

class AuthScreen extends StatefulWidget {
  final bool register;
  const AuthScreen({super.key, required this.register});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _handle = TextEditingController();
  DateTime? _birth;
  bool _busy = false, _obscure = true, _accepted = false;

  String _fmt(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickBirth() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _birth ?? DateTime(now.year - 25),
      firstDate: DateTime(now.year - 110),
      lastDate: now,
      helpText: 'Fecha de nacimiento',
      locale: const Locale('es'),
    );
    if (d != null) setState(() => _birth = d);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (widget.register && _birth == null) return showInfo(context, 'Indica tu fecha de nacimiento');
    if (widget.register && !_accepted) return showInfo(context, 'Debes aceptar las normas de la comunidad');
    setState(() => _busy = true);
    final s = context.read<Session>();
    try {
      if (widget.register) {
        await s.register(email: _email.text.trim(), password: _password.text, displayName: _name.text.trim(), kivoraId: _handle.text.trim().replaceFirst('@', ''), birthDate: _fmt(_birth!));
      } else {
        await s.login(_email.text.trim(), _password.text);
      }
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reg = widget.register;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(actions: [
        IconButton(icon: const Icon(Icons.dns_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerSettingsScreen()))),
      ]),
      body: AuroraBackground(
        child: SafeArea(
          child: Form(
            key: _form,
            child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 24), children: [
              const Align(alignment: Alignment.centerLeft, child: KLogo(size: 56)),
              const SizedBox(height: 20),
              Text(reg ? 'Crea tu cuenta' : 'Bienvenido de nuevo', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              const SizedBox(height: 6),
              Text(reg ? 'Una cuenta. Todos los universos.' : 'Entra con tu email o tu ID de KIVORA.', style: const TextStyle(color: K.textDim)),
              const SizedBox(height: 28),
              if (reg) ...[
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nombre visible', prefixIcon: Icon(Icons.person_outline)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Escribe tu nombre' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _handle,
                  decoration: const InputDecoration(labelText: 'ID de KIVORA', prefixText: '@', helperText: 'Así te encontrarán. Nadie verá tu teléfono ni tu email.'),
                  validator: (v) => RegExp(r'^@?[a-zA-Z0-9_.]{3,24}$').hasMatch(v ?? '') ? null : '3-24 caracteres: letras, números, _ o .',
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: reg ? 'Email' : 'Email o ID de KIVORA', prefixIcon: const Icon(Icons.alternate_email)),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Campo obligatorio';
                  if (reg && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) return 'Email no válido';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _obscure = !_obscure)),
                ),
                validator: (v) => (v == null || (reg ? v.length < 8 : v.isEmpty)) ? (reg ? 'Mínimo 8 caracteres' : 'Campo obligatorio') : null,
              ),
              if (reg) ...[
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _pickBirth,
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Fecha de nacimiento', prefixIcon: Icon(Icons.cake_outlined), helperText: 'Privada. Se usa para proteger a menores y para el acceso a RETRO (+18).'),
                    child: Text(_birth == null ? 'Seleccionar' : '${_birth!.day}/${_birth!.month}/${_birth!.year}', style: TextStyle(color: _birth == null ? K.textDim : K.text)),
                  ),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: _accepted,
                  onChanged: (v) => setState(() => _accepted = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Acepto las normas: sin acoso, amenazas, estafas ni contenido ilegal. Puedo exportar o borrar mis datos cuando quiera.', style: TextStyle(fontSize: 13, color: K.textDim)),
                ),
              ],
              const SizedBox(height: 22),
              GradientButton(label: reg ? 'Crear cuenta' : 'Entrar', loading: _busy, onPressed: _submit),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => AuthScreen(register: !reg))),
                child: Text(reg ? '¿Ya tienes cuenta? Inicia sesión' : '¿Nuevo en KIVORA? Crea una cuenta'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
