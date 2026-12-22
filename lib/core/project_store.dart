// مكتبة المشاريع: كل مشروع في ملف مستقل داخل مجلد التطبيق، مع فهرس للأسماء.
// الكتابة آمنة: ملف مؤقت ثم إعادة تسمية، مع الاحتفاظ بالنسخة السابقة (.bak).
import 'dart:convert';
import 'dart:io';
import 'legacy.dart';
import 'numbers.dart';
import 'project.dart';

class ProjectInfo {
  final String id;
  String name;
  int updated; // ملّي ثانية
  int plots;
  ProjectInfo(this.id, this.name, this.updated, this.plots);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'updated': updated, 'plots': plots};
}

class ProjectStore {
  final Directory dir;
  ProjectStore(this.dir);

  final List<ProjectInfo> _items = [];
  int _seq = 0; // آخر رقم استُعمل في «مشروع N»
  int _lastId = 0;
  String? current;

  /// ملف قديم تعذرت قراءته أثناء النقل (يبقى على القرص).
  bool legacyFailed = false;

  static final _nameRe = RegExp(r'^مشروع (\d+)$');

  /// الأحدث تعديلاً أولاً.
  List<ProjectInfo> get items => List<ProjectInfo>.from(_items)..sort((a, b) => b.updated.compareTo(a.updated));

  ProjectInfo? info(String id) {
    for (final e in _items) {
      if (e.id == id) return e;
    }
    return null;
  }

  File _file(String id) => File('${dir.path}/$id.lmap');
  File get _index => File('${dir.path}/index.json');

  // كل عمليات الكتابة تمر من طابور واحد كي لا تتداخل
  Future<void> _queue = Future<void>.value();
  Future<void> _locked(Future<void> Function() fn) {
    final r = _queue.then((_) => fn());
    _queue = r.catchError((_) {});
    return r;
  }

  Future<void> _safeWrite(File f, String data) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(data, flush: true);
    if (await f.exists()) await f.rename('${f.path}.bak');
    await tmp.rename(f.path);
  }

  Future<void> _saveIndex() => _safeWrite(_index, jsonEncode({'seq': _seq, 'current': current, 'items': _items.map((e) => e.toJson()).toList()}));

  /// يقرأ المشروع، وإن كان الملف تالفاً يقرأ النسخة السابقة. null إن تعذر الاثنان.
  Future<Project?> read(String id) async {
    await _queue;
    for (final path in [_file(id).path, '${_file(id).path}.bak']) {
      try {
        return importProject(await File(path).readAsString());
      } catch (_) {}
    }
    return null;
  }

  Future<void> load({File? legacy}) async {
    await dir.create(recursive: true);
    _items.clear();
    for (final path in [_index.path, '${_index.path}.bak']) {
      try {
        final j = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
        final list = [
          for (final e in j['items'] as List)
            ProjectInfo(e['id'] as String, e['name'] as String, (e['updated'] as num).toInt(), (e['plots'] as num).toInt())
        ];
        _items.addAll(list);
        _seq = (j['seq'] as num).toInt();
        current = j['current'] as String?;
        break;
      } catch (_) {}
    }
    // طابق الفهرس مع الملفات الموجودة (يعيد بناءه إن ضاع)
    final ids = <String>{};
    await for (final e in dir.list()) {
      final mm = RegExp(r'^(p\d+)\.lmap(\.bak)?$').firstMatch(e.uri.pathSegments.last);
      if (mm != null) ids.add(mm.group(1)!);
    }
    _items.removeWhere((e) => !ids.contains(e.id));
    for (final id in ids) {
      if (info(id) != null) continue;
      final p = await read(id);
      if (p == null) continue;
      _items.add(ProjectInfo(id, p.name, int.parse(id.substring(1)), p.plots.length));
    }
    // انقل الحفظ التلقائي القديم إلى المكتبة
    if (legacy != null && await legacy.exists()) {
      try {
        final p = importProject(await legacy.readAsString());
        if (p.name.trim().isEmpty || p.name == 'مخطط جديد') p.name = nextName();
        p.name = uniqueName(p.name);
        final id = newId();
        await write(id, p.encode(), name: p.name, plots: p.plots.length);
        await setCurrent(id);
        await legacy.rename('${legacy.path}.migrated');
      } catch (_) {
        legacyFailed = true;
      }
    }
  }

  String newId() {
    var t = DateTime.now().millisecondsSinceEpoch;
    if (t <= _lastId) t = _lastId + 1;
    while (info('p$t') != null) {
      t++;
    }
    _lastId = t;
    return 'p$t';
  }

  /// «مشروع ١»، «مشروع ٢»... لا يُعاد استعمال رقم بعد الحذف.
  String nextName() {
    var mx = _seq;
    for (final e in _items) {
      final mm = _nameRe.firstMatch(toAsciiDigits(e.name));
      final n = mm == null ? 0 : (int.tryParse(mm.group(1)!) ?? 0);
      if (n > mx) mx = n;
    }
    _seq = mx + 1;
    return 'مشروع ${toArabicDigits(_seq)}';
  }

  /// يضيف (٢)، (٣)... إن كان الاسم مستعملاً في مشروع آخر.
  String uniqueName(String name, {String? except}) {
    bool used(String n) => _items.any((e) => e.id != except && e.name == n);
    var out = name;
    for (var i = 2; used(out); i++) {
      out = '$name (${toArabicDigits(i)})';
    }
    return out;
  }

  Future<void> write(String id, String data, {required String name, required int plots}) => _locked(() async {
        await _safeWrite(_file(id), data);
        final now = DateTime.now().millisecondsSinceEpoch;
        final e = info(id);
        if (e == null) {
          _items.add(ProjectInfo(id, name, now, plots));
        } else {
          e
            ..name = name
            ..updated = now
            ..plots = plots;
        }
        await _saveIndex();
      });

  Future<void> setCurrent(String id) => _locked(() async {
        current = id;
        await _saveIndex();
      });

  Future<void> delete(String id) => _locked(() async {
        for (final path in [_file(id).path, '${_file(id).path}.bak', '${_file(id).path}.tmp']) {
          final f = File(path);
          if (await f.exists()) await f.delete();
        }
        _items.removeWhere((e) => e.id == id);
        if (current == id) current = null;
        await _saveIndex();
      });
}
