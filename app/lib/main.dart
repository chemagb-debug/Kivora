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
}

class KivoraApp extends StatelessWidget {
  const KivoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
        return s.loggedIn ? const HomeShell() : const WelcomeScreen();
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
