// الملفات: حفظ مباشر في الهاتف (نافذة اختيار مكان الحفظ)، فتح.
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

class PickedFile {
  final String name;
  final Uint8List bytes;
  PickedFile(this.name, this.bytes);
}

class IoService {
  /// يحفظ الملف على الجهاز؛ يعيد المسار أو null عند الإلغاء.
  static Future<String?> save(String name, Uint8List bytes) async {
    try {
      final r = await FilePicker.platform.saveFile(dialogTitle: 'حفظ', fileName: name, bytes: bytes, type: FileType.any);
      if (r == null) return null; // ألغى المستخدم
      // على سطح المكتب (ويندوز/لينكس/ماك) يعيد المنتقي المسار فقط دون كتابة الملف
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) await File(r).writeAsBytes(bytes);
      return r;
    } catch (_) {}
    // احتياط: مجلد التطبيق
    try {
      final d = await getApplicationDocumentsDirectory();
      final f = File('${d.path}/$name');
      await f.writeAsBytes(bytes);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  static Future<PickedFile?> pick({bool image = false}) async {
    final r = await FilePicker.platform.pickFiles(type: image ? FileType.image : FileType.any, withData: true);
    if (r == null || r.files.isEmpty) return null;
    final f = r.files.first;
    Uint8List? b = f.bytes;
    if (b == null && f.path != null) b = await File(f.path!).readAsBytes();
    if (b == null) return null;
    return PickedFile(f.name, b);
  }

  static Future<Directory> docsDir() => getApplicationDocumentsDirectory();
}
