import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../ui/widgets.dart';

class ServerSettingsScreen extends StatefulWidget {
  const ServerSettingsScreen({super.key});
  @override
  State<ServerSettingsScreen> createState() => _ServerSettingsScreenState();
}

class _ServerSettingsScreenState extends State<ServerSettingsScreen> {
  late final TextEditingController _url;
  String? _status;
  bool _ok = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: context.read<Session>().serverUrl);
  }

  Future<void> _test() async {
    final s = context.read<Session>();
    setState(() { _busy = true; _status = null; });
    await s.setServer(_url.text);
    try {
      final info = await s.checkServer();
      setState(() { _ok = true; _status = 'Conectado a ${info['name']} ${info['version']} (fase ${info['phase']})'; });
    } catch (e) {
      setState(() { _ok = false; _status = e.toString(); });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Servidor KIVORA')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text('Dirección del backend al que se conecta la app.', style: TextStyle(color: K.textDim)),
        const SizedBox(height: 16),
        TextField(controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'URL del servidor', hintText: 'https://api.tudominio.com')),
        const SizedBox(height: 16),
        GradientButton(label: 'Guardar y probar', loading: _busy, onPressed: _test),
        if (_status != null) ...[
          const SizedBox(height: 16),
          Row(children: [
            Icon(_ok ? Icons.check_circle : Icons.error_outline, color: _ok ? K.turquoise : K.danger),
            const SizedBox(width: 8),
            Expanded(child: Text(_status!)),
          ]),
        ],
        const SizedBox(height: 28),
        const Glass(
          child: Text(
            'Ejemplos:\n'
            '• Emulador Android con el backend en tu PC: http://10.0.2.2:8080\n'
            '• Móvil en la misma Wi-Fi que tu PC: http://IP-DE-TU-PC:8080 (p. ej. http://192.168.1.50:8080)\n'
            '• Servidor en Internet: https://api.tudominio.com\n\n'
            'En producción usa siempre https.',
            style: TextStyle(color: K.textDim, height: 1.5),
          ),
        ),
      ]),
    );
  }
}
