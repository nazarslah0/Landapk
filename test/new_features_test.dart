import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/sides.dart';
import 'package:land_native/core/model.dart';
import 'package:land_native/core/subdivide.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/stats.dart';

void main() {
  test('قطعة بالأبعاد: عرض 15 × طول 20 = 300', () {
    final pr = Project();
    final p = pr.addPlotSized(const P(0, 0), 15, 20, no: '7');
    expect(p.area, closeTo(300, 1e-9));
    expect(p.no, '7');
    expect(p.edgeText(0), '15م');
    expect(p.edgeText(1), '20م');
  });

  test('محاذاة لليسار', () {
    final pr = Project();
    final a = pr.addPlotSized(const P(0, 0), 10, 10);
    final b = pr.addPlotSized(const P(30, 5), 10, 10);
    pr.alignObjs([a.id, b.id], 'left');
    expect(b.bounds.x0, closeTo(0, 1e-9));
  });

  test('توزيع متساوٍ أفقياً', () {
    final pr = Project();
    final a = pr.addPlotSized(const P(0, 0), 10, 10);
    final b = pr.addPlotSized(const P(12, 0), 10, 10);
    final c = pr.addPlotSized(const P(50, 0), 10, 10);
    pr.distributeObjs([a.id, b.id, c.id], horizontal: true);
    expect(b.bounds.x0, closeTo(25, 1e-9));
  });

  test('الإحصائيات والأرقام المكررة', () {
    final pr = Project();
    pr.addPlotSized(const P(0, 0), 15, 20, no: '1');
    pr.addPlotSized(const P(20, 0), 15, 20, no: '1');
    pr.addPlotSized(const P(40, 0), 10, 20, no: '3');
    final s = plotStats(pr);
    expect(s.count, 3);
    expect(s.total, closeTo(800, 1e-6));
    expect(s.groups[300], 2);
    expect(s.duplicates, ['1']);
  });

  test('خيارات الإظهار تُحفظ وتُستعاد', () {
    final pr = Project();
    pr.showArea = false;
    pr.showEdges = false;
    final q = Project()..loadJson(Map<String, dynamic>.from(pr.toJson() as Map));
    expect(q.showArea, false);
    expect(q.showEdges, false);
  });

  test('تعديل أطوال الأضلاع الأربعة فعلياً', () {
    final r = [P(0, 0), P(12, 0), P(12, 20), P(0, 20)];
    final same = fitQuadSides(r, [12, 20, 12, 20])!;
    expect(polyArea(same), closeTo(240, .01));
    final q = fitQuadSides(r, [15, 20, 12, 20])!;
    final ls = [for (int i = 0; i < 4; i++) q[i].distTo(q[(i + 1) % 4])];
    expect(ls[0], closeTo(15, .001));
    expect(ls[1], closeTo(20, .001));
    expect(ls[2], closeTo(12, .001));
    expect(ls[3], closeTo(20, .001));
    expect(fitQuadSides(r, [12, 20, 40, 1]), isNull);
    final e = resizeSideEnd(r, 0, 15);
    expect(e[1].x, closeTo(15, 1e-9));
  });

  test('قطعة بثلاثة أضلاع: يُحسب الرابع (واجهة مائلة)', () {
    final q = threeSidePlot(25, 12, 22, 90, 90)!;
    expect(q[0].distTo(q[1]), closeTo(25, 1e-9));
    expect(q[1].distTo(q[2]), closeTo(12, 1e-9));
    expect(q[2].distTo(q[3]), closeTo(22, 1e-9));
    expect(q[3].distTo(q[0]), closeTo(math.sqrt(144 + 9), 1e-9)); // الواجهة المائلة
    expect(polyArea(q), closeTo(12 * (25 + 22) / 2, 1e-9));
    expect(threeSidePlot(25, 12, 22, 0, 90), isNull);
  });

  test('تقسيم أرض مستطيلة: 10 قطع × 300 بالضبط', () {
    final r = subdivideLand([P(0, 0), P(60, 0), P(60, 50), P(0, 50)], front: 0, area: 300, width: 12);
    expect(r.error, isNull);
    expect(r.plots.length, 10);
    expect(r.rows, 2);
    for (final p in r.plots) {
      expect(polyArea(p), closeTo(300, 1e-6));
    }
  });

  test('تقسيم أرض غير منتظمة: مساحات متساوية تماماً من أي واجهة', () {
    final q = [P(0, 0), P(46.8, 0), P(52, 50), P(0, 50.5)];
    final tot = polyArea(q);
    for (int f = 0; f < 4; f++) {
      final r = subdivideLand(q, front: f, area: 300, width: 12);
      expect(r.error, isNull);
      double sum = 0;
      for (final p in r.plots) {
        sum += polyArea(p);
        expect(polyArea(p), closeTo(tot / r.plots.length, 1e-6));
      }
      expect(sum, closeTo(tot, 1e-6));
    }
  });

  test('تقسيم أرض: وضع المساحة بالضبط والباقي قطعة منفصلة', () {
    final q = [P(0, 0), P(46.8, 0), P(52, 50), P(0, 50.5)];
    final r = subdivideLand(q, front: 1, area: 300, width: 12, equal: false);
    expect(r.plots.length, 9);
    for (int i = 0; i < 8; i++) {
      expect(polyArea(r.plots[i]), closeTo(300, 1e-6));
    }
    expect(r.leftover, closeTo(polyArea(q) - 2400, 1e-4));
  });

  test('سهام الاتجاهات: حفظ وتحميل ودوران', () {
    final k = Compass(5, 'TEXT', const P(10, 10), 20, 4)..rot = 90;
    final back = Obj.fromJson(jsonDecode(jsonEncode(k.toJson())) as Map<String, dynamic>) as Compass;
    expect(back.len, 20);
    expect(back.fs, 4);
    expect(back.rot, 90);
    expect(back.tip(0).distTo(back.c), closeTo(20, 1e-9));
    expect((back.tip(0).x - back.c.x).abs(), closeTo(20, 1e-6)); // الشمال بعد 90° صار أفقياً
  });

  test('ربط الأبعاد: يُحفظ، ويمسح الأرقام الثابتة بدل تثبيتها', () {
    final pr = Project();
    final p = pr.addPlotSized(const P(0, 0), 12, 20);
    pr.fixLabels(p);
    expect(p.lab.isNotEmpty, true);
    pr.linkDims = true;
    pr.fixLabels(p);
    expect(p.lab.isEmpty, true);
    final pr2 = Project()..loadJson(jsonDecode(pr.encode()) as Map<String, dynamic>);
    expect(pr2.linkDims, true);
  });
}
