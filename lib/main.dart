import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

const _bg = Color(0xFF171A1F);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: _bg,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: _bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'مخطط الأراضي',
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: _bg,
          colorSchemeSeed: const Color(0xFF4DA3FF),
          useMaterial3: true,
        ),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const MapPage(),
      );
}

class MapPage extends StatefulWidget {
  const MapPage({super.key});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  WebViewController? c;
  late SharedPreferences prefs;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    final ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(_bg)
      // حفظ الملفات (PDF / DXF / PNG / CSV / مشروع) على الهاتف عبر نافذة «حفظ باسم» (وليس مشاركة)
      ..addJavaScriptChannel('FlutterSave', onMessageReceived: (m) async {
        final j = jsonDecode(m.message);
        final name = (j['name'] as String).replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final bytes = Uint8List.fromList(base64Decode(j['b64'] as String));
        try {
          final saved = await FilePicker.platform.saveFile(dialogTitle: 'حفظ الملف', fileName: name, bytes: bytes);
          if (saved != null) _msg('تم حفظ الملف: $name');
        } catch (e) {
          // احتياط: إن تعذّرت نافذة الحفظ نستخدم المشاركة حتى لا يضيع الملف
          try {
            final dir = await getTemporaryDirectory();
            final f = File('${dir.path}/$name');
            await f.writeAsBytes(bytes);
            await Share.shareXFiles([XFile(f.path)]);
          } catch (e2) {
            _msg('تعذر الحفظ: $e2');
          }
        }
      })
      // فتح مشروع (.lmap) أو ملف DXF من الجهاز
      ..addJavaScriptChannel('FlutterOpen', onMessageReceived: (m) async {
        try {
          final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
          if (r == null || r.files.isEmpty) return;
          final pf = r.files.single;
          final bytes = pf.bytes ?? await File(pf.path!).readAsBytes();
          final text = utf8.decode(bytes, allowMalformed: true);
          await c?.runJavaScript('window.openFile(${jsonEncode(pf.name)}, ${jsonEncode(text)})');
        } catch (e) {
          _msg('تعذر فتح الملف: $e');
        }
      })
      // اختيار صورة مرجعية من المعرض
      ..addJavaScriptChannel('FlutterImage', onMessageReceived: (m) async {
        try {
          final r = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
          if (r == null || r.files.isEmpty) return;
          final pf = r.files.single;
          final bytes = pf.bytes ?? await File(pf.path!).readAsBytes();
          final ext = (pf.extension ?? 'jpeg').toLowerCase();
          final mime = ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
          await c?.runJavaScript('window.openImage(${jsonEncode(pf.name)}, ${jsonEncode('data:$mime;base64,${base64Encode(bytes)}')})');
        } catch (e) {
          _msg('تعذر فتح الصورة: $e');
        }
      })
      // حفظ المخطط تلقائياً على الجهاز
      ..addJavaScriptChannel('FlutterStore', onMessageReceived: (m) {
        prefs.setString('map', m.message);
      })
      ..setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        final s = prefs.getString('map');
        if (s != null) c?.runJavaScript('window.restore(${jsonEncode(s)})');
      }))
      ..loadFlutterAsset('assets/index.html');
    setState(() => c = ctl);
  }

  void _msg(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // زر الرجوع: يغلق الحوار/الأداة أولاً، ثم يخرج من التطبيق
  Future<void> _back() async {
    try {
      final r = await c?.runJavaScriptReturningResult('window.onBack()');
      if (r.toString() == 'true') return;
    } catch (_) {}
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Scaffold(
          backgroundColor: _bg,
          body: SafeArea(
            bottom: false,
            child: c == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(controller: c!),
          ),
        ),
      );
}
