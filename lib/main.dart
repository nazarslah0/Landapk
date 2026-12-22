import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ui/app_state.dart';
import 'ui/editor_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));
  runApp(const LandApp());
}

class LandApp extends StatefulWidget {
  const LandApp({super.key});
  @override
  State<LandApp> createState() => _LandAppState();
}

class _LandAppState extends State<LandApp> with WidgetsBindingObserver {
  final app = AppState();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    app.init();
    app.addListener(() => setState(() {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) app.flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ThemeData th(Brightness b) => ThemeData(
          useMaterial3: true,
          colorSchemeSeed: const Color(0xFF1D4ED8),
          brightness: b,
          visualDensity: VisualDensity.compact,
        );
    return MaterialApp(
      title: 'مخطط الأراضي',
      debugShowCheckedModeBanner: false,
      theme: th(Brightness.light),
      darkTheme: th(Brightness.dark),
      themeMode: app.dark ? ThemeMode.dark : ThemeMode.light,
      builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
      home: app.ready ? EditorPage(app) : const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
