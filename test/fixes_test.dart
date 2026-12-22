import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/dxf.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/sides.dart';
import 'package:land_native/core/stats.dart';

void main() {
  void check(List<P> v, int i, double len) {
    final n = v.length;
    final l = [for (var k = 0; k < n; k++) v[k].distTo(v[(k + 1) % n])];
    l[i] = len;
    final o = resizeSides(v, l)!;
    for (var k = 0; k < n; k++) {
      expect(o[k].distTo(o[(k + 1) % n]), closeTo(l[k], .001), reason: 'side $k');
    }
  }

  test('كل الأضلاع المطلوبة تتحقق (مثلث وخماسي)', () {
    check(const [P(0, 0), P(30, 0), P(0, 40)], 1, 60);
    check(const [P(0, 0), P(20, 0), P(25, 15), P(10, 25), P(-5, 15)], 1, 20);
  });

  test('أطوال مستحيلة تُرفض', () {
    expect(resizeSides(const [P(0, 0), P(30, 0), P(0, 40)], [30, 100, 40]), isNull);
  });

  test('التقسيم يبقي الرصيف، والتراجع يبقي الاسم', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(20, 10));
    pr.addSidewalk([p.id], 3);
    pr.pushUndo();
    final made = pr.splitPlot(p.id, () => [pr.addRect(const P(0, 0), const P(10, 10)), pr.addRect(const P(10, 0), const P(20, 10))]);
    expect(pr.blocks.single.ids, made.map((e) => e.id).toList());
    pr.name = 'أرضي';
    pr.undo();
    expect(pr.name, 'أرضي');
  });

  test('نسخ قطعة برقم عربي يعطي رقماً جديداً', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(10, 10))..no = '٥';
    final id = pr.copy([p.id], 20, 0).single;
    expect(pr.plots.firstWhere((e) => e.id == id).no, '٦');
  });

  test('مساحة مخالفة للرسم تظهر، والعربية في DXF مرمّزة', () {
    final pr = Project();
    pr.addRect(const P(0, 0), const P(10, 10)).lab['a'] = '١٥٠م²';
    expect(plotStats(pr).mismatch.length, 1);
    expect(dxfText('م2'), r'\U+06452');
  });
}
