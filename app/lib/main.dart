import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' hide GlobalMaterialLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'screens/welcome.dart';
import 'screens/home_shell.dart';
import 'ui/widgets.dart';
import 'core/models.dart';
import 'screens/call/call_screen.dart';
import 'screens/phone_verify_screen.dart';
import 'screens/private/chat_screen.dart';

/// Navegador global: permite abrir la pantalla de llamada o un chat desde fuera del árbol de widgets.
final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: K.graphite,
  ));
  final session = Session();
  runApp(ChangeNotifierProvider.value(value: session, child: const KivoraApp()));
  await session.init();
  session.calls.onIncoming = () {
    navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const CallScreen()));
  };
  session.notifications.onOpenConversation = (id) async {
    try {
      final r = await session.api.get('/v1/conversations/$id');
      final conv = Conversation.fromJson(r['conversation']);
      navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => ChatScreen(conversation: conv)));
    } catch (_) {}
  };
}

class KivoraApp extends StatelessWidget {
  const KivoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'KIVORA',
      debugShowCheckedModeBanner: false,
      theme: K.theme(),
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Consumer<Session>(builder: (context, s, _) {
        if (!s.ready) return const _Splash();
        if (!s.loggedIn) return const WelcomeScreen();
        return s.needsPhone ? const PhoneVerifyScreen() : const HomeShell();
      }),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        body: AuroraBackground(child: Center(child: KLogo(size: 88))),
      );
}
