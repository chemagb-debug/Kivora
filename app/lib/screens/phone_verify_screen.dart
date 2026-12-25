import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

/// Verificación del número de teléfono, gratis y sin SMS:
/// el usuario envía por WhatsApp un código al número de KIVORA y el servidor confirma su número.
class PhoneVerifyScreen extends StatefulWidget {
  /// true si se abre desde el perfil (se puede cerrar); false si es obligatoria al entrar.
  final bool optional;
  const PhoneVerifyScreen({super.key, this.optional = false});
  @override
  State<PhoneVerifyScreen> createState() => _PhoneVerifyScreenState();
}

class _PhoneVerifyScreenState extends State<PhoneVerifyScreen> {
  Map<String, dynamic>? _challenge;
  bool _busy = false;
  Timer? _poll;
  StreamSubscription? _sub;
  final _devPhone = TextEditingController(text: '+34');

  Session get _s => context.read<Session>();

  @override
  void initState() {
    super.initState();
    _sub = _s.realtime.events.listen((e) {
      if (e['type'] == 'phone.verified') _done();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _sub?.cancel();
    _devPhone.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    _poll?.cancel();
    await _s.reloadMe();
    if (!mounted) return;
    showInfo(context, 'Número verificado: ${_s.me?.phone ?? ''}');
    if (widget.optional) Navigator.of(context).maybePop();
  }

  Future<void> _startWhatsApp() async {
    setState(() => _busy = true);
    try {
      final c = await _s.api.post('/v1/phone/challenge') as Map<String, dynamic>;
      setState(() => _challenge = c);
      final url = c['whatsappUrl'] as String?;
      if (url != null) {
        final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        if (!ok && mounted) showError(context, 'No se pudo abrir WhatsApp. Envía el código a mano.');
      }
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 4), (_) async {
        try {
          final st = await _s.api.get('/v1/phone/status');
          if (st['verified'] == true) _done();
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _devVerify() async {
    setState(() => _busy = true);
    try {
      await _s.api.post('/v1/phone/dev-verify', {'phone': _devPhone.text.replaceAll(' ', '')});
      await _done();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final dev = s.phoneProvider == 'dev';
    final c = _challenge;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tu número de teléfono'),
        automaticallyImplyLeading: widget.optional,
        actions: [if (!widget.optional) TextButton(onPressed: s.logout, child: const Text('Salir'))],
      ),
      body: AuroraBackground(
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const Icon(Icons.verified_user_outlined, size: 56, color: K.turquoise),
            const SizedBox(height: 16),
            const Text('Verifica tu número', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text(
              'Así tus amigos te encuentran desde su agenda y tú ves quién usa KIVORA. Tu número nunca se muestra en tu perfil.',
              textAlign: TextAlign.center,
              style: TextStyle(color: K.textDim),
            ),
            const SizedBox(height: 28),
            if (dev) ...[
              const Glass(child: Text('Servidor en modo de pruebas: el número se acepta sin comprobarlo.', style: TextStyle(color: Colors.orange))),
              const SizedBox(height: 16),
              TextField(controller: _devPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Número (formato internacional)')),
              const SizedBox(height: 16),
              GradientButton(label: 'Verificar (modo pruebas)', onPressed: _busy ? null : _devVerify),
            ] else ...[
              Glass(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Cómo funciona', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text('1. Toca el botón: se abrirá WhatsApp con un mensaje ya escrito.\n2. Envíalo sin cambiarlo.\n3. Vuelve a KIVORA: tu número quedará verificado en unos segundos.\n\nNo cuesta nada y no recibirás SMS.',
                      style: TextStyle(color: K.textDim, height: 1.4)),
                  if (c != null) ...[
                    const SizedBox(height: 12),
                    SelectableText('Si WhatsApp no se abre, envía este mensaje: ${c['text']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ]),
              ),
              const SizedBox(height: 20),
              GradientButton(label: c == null ? 'Verificar con WhatsApp' : 'Abrir WhatsApp de nuevo', onPressed: _busy ? null : _startWhatsApp),
              if (c != null) ...[
                const SizedBox(height: 16),
                const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 10),
                  Text('Esperando tu mensaje…', style: TextStyle(color: K.textDim)),
                ]),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}
