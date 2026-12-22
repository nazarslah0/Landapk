import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/numbers.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/project_store.dart';

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('lmap'));
  tearDown(() async => tmp.delete(recursive: true));

  Future<ProjectStore> open({File? legacy}) async {
    final s = ProjectStore(Directory('${tmp.path}/projects'));
    await s.load(legacy: legacy);
    return s;
  }

  Future<String> add(ProjectStore s) async {
    final p = Project()..name = s.nextName();
    final id = s.newId();
    await s.write(id, p.encode(), name: p.name, plots: 0);
    return id;
  }

  test('الأرقام العربية والفارسية', () {
    expect(parseNum('١٥'), 15);
    expect(parseNum('۱۲٫۵'), 12.5);
    expect(parseNum('7,25'), 7.25);
    expect(parseNum('abc'), isNull);
  });

  test('أسماء متسلسلة لا تتكرر بعد الحذف', () async {
    var s = await open();
    await add(s);
    final b = await add(s);
    expect(s.info(b)!.name, 'مشروع ٢');
    await s.delete(b);
    s = await open();
    final c = await add(s);
    expect(s.info(c)!.name, 'مشروع ٣');
    expect(s.items.length, 2);
  });

  test('ملف تالف تُقرأ نسخته السابقة، وضياع الفهرس لا يضيّع المشاريع', () async {
    var s = await open();
    final id = await add(s);
    final p = (await s.read(id))!..name = 'أرضي';
    await s.write(id, p.encode(), name: p.name, plots: 0);
    File('${s.dir.path}/$id.lmap').writeAsStringSync('{تالف');
    expect((await s.read(id))!.name, 'مشروع ١');
    File('${s.dir.path}/index.json').deleteSync();
    File('${s.dir.path}/index.json.bak').deleteSync();
    s = await open();
    expect(s.items.single.id, id);
  });

  test('نقل الحفظ التلقائي القديم', () async {
    final old = File('${tmp.path}/autosave.lmap')..writeAsStringSync(Project().encode());
    final s = await open(legacy: old);
    expect(s.items.single.name, 'مشروع ١');
    expect(s.current, s.items.single.id);
    expect(old.existsSync(), isFalse);
  });

  test('الاسم المكرر يأخذ رقماً', () async {
    final s = await open();
    await add(s);
    expect(s.uniqueName('مشروع ١'), 'مشروع ١ (٢)');
  });
}
