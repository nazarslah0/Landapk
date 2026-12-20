import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/blockfill.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/sides.dart';
import 'package:land_native/core/gapstreets.dart';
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

  test('تعبئة بلوك بنقرة: صفوف وأعمدة ملتصقة بالحدود', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(112, 0), P(112, 72), P(0, 72)], 12, closed: true);
    final r = fillBlock(pr, P(56, 36), w: 15, l: 20, rows: 3, cols: 6);
    expect(r.error, isNull);
    expect(r.plots.length, 18);
    double minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9, total = 0;
    for (final p in r.plots) {
      double a = 0;
      for (int i = 0; i < 4; i++) {
        final u = p[i], v = p[(i + 1) % 4];
        a += u.x * v.y - v.x * u.y;
        minX = u.x < minX ? u.x : minX;
        maxX = u.x > maxX ? u.x : maxX;
        minY = u.y < minY ? u.y : minY;
        maxY = u.y > maxY ? u.y : maxY;
      }
      total += a.abs() / 2;
    }
    expect(minX, closeTo(6, .01));
    expect(maxX, closeTo(106, .01));
    expect(minY, closeTo(6, .01));
    expect(maxY, closeTo(66, .01));
    expect(total, closeTo(6000, 1)); // بلا أي فراغ
  });

  test('عدد القطع أقل من الصفوف×الأعمدة', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(112, 0), P(112, 72), P(0, 72)], 12, closed: true);
    final r = fillBlock(pr, P(56, 36), w: 15, l: 20, rows: 3, cols: 6, count: 10);
    expect(r.plots.length, 10);
  });

  test('بلوك مائل: توزيع متساوٍ بلا فراغ', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(120, 10)], 10);
    pr.addRoad([P(120, 10), P(110, 80)], 10);
    pr.addRoad([P(110, 80), P(0, 70)], 10);
    pr.addRoad([P(0, 70), P(0, 0)], 10);
    final r = fillBlock(pr, P(55, 40), w: 15, l: 20, rows: 3, cols: 5);
    expect(r.error, isNull);
    expect(r.plots.length, 15);
    final areas = r.plots.map((p) {
      double a = 0;
      for (int i = 0; i < 4; i++) {
        final u = p[i], v = p[(i + 1) % 4];
        a += u.x * v.y - v.x * u.y;
      }
      return a.abs() / 2;
    }).toList();
    areas.sort();
    expect(areas.last / areas.first, lessThan(1.1)); // متقاربة جداً
  });

  test('صفوف وأعمدة تلقائية من الأبعاد', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(112, 0), P(112, 72), P(0, 72)], 12, closed: true);
    final r = fillBlock(pr, P(56, 36), w: 15, l: 20, rows: 0, cols: 0);
    expect(r.error, isNull);
    expect(r.plots.length, 21); // 100/15 ≈ 7 عموداً × 60/20 = 3 صفوف
  });

  test('بلوك مفتوح يعيد خطأ', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(100, 0)], 12);
    final r = fillBlock(pr, P(50, 40), w: 15, l: 20, rows: 2, cols: 3);
    expect(r.error, isNotNull);
  });

  test('تعبئة بلوك مع رصيف: القطع لا تتمدد فوق الرصيف', () {
    final pr = Project();
    pr.addRoad([P(0, 0), P(112, 0), P(112, 72), P(0, 72)], 12, closed: true);
    final r = fillBlock(pr, P(56, 36), w: 15, l: 20, rows: 3, cols: 6, sidewalk: 3);
    expect(r.error, isNull);
    double minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9;
    for (final p in r.plots) {
      for (final u in p) {
        minX = u.x < minX ? u.x : minX;
        maxX = u.x > maxX ? u.x : maxX;
        minY = u.y < minY ? u.y : minY;
        maxY = u.y > maxY ? u.y : maxY;
      }
    }
    expect(minX, closeTo(9, .01)); // 6 نصف الشارع + 3 رصيف
    expect(maxX, closeTo(103, .01));
    expect(minY, closeTo(9, .01));
    expect(maxY, closeTo(63, .01));
  });

  List<P> rectP(double x0, double y0, double x1, double y1) => [P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1)];

  test('شوارع بين البلوكات: فراغ 10م يصير شارع 4م + رصيفان 3م', () {
    final r = buildGapStreets([rectP(0, 0, 50, 50), rectP(60, 0, 110, 50)]);
    expect(r.error, isNull);
    expect(r.roads.length, 1);
    expect(r.roads.first.w, closeTo(4, .01));
    expect(r.sidewalk[0], closeTo(3, .01));
    expect(r.sidewalk[1], closeTo(3, .01));
    expect((r.roads.first.a.x - 55).abs() < .01 && (r.roads.first.b.x - 55).abs() < .01, true);
  });

  test('شوارع بين البلوكات: فراغ ضيق 5م يُبنى بأقصى ما يتسع والرصيف يصغر', () {
    final r = buildGapStreets([rectP(0, 0, 50, 50), rectP(55, 0, 105, 50)]);
    expect(r.roads.length, 1);
    expect(r.roads.first.w, closeTo(3, .01)); // الحد الأدنى للشارع
    expect(r.sidewalk[0], closeTo(1, .01)); // (5-3)/2
  });

  test('شوارع بين البلوكات: مخطط بستة بلوكات يملأ كل الفراغات', () {
    const k = 1 / 7.5;
    List<P> b(double a, double c, double d, double e) => rectP(a * k, c * k, d * k, e * k);
    final r = buildGapStreets([
      b(80, 83, 802, 357),
      b(859, 80, 1160, 987),
      b(81, 430, 381, 1670),
      b(445, 430, 815, 987),
      b(449, 1059, 1164, 1333),
      b(449, 1393, 1160, 1667),
    ]);
    expect(r.error, isNull);
    expect(r.roads.length, greaterThanOrEqualTo(6));
    // لا يتسع أي شارع أكثر من فراغه
    for (final g in r.roads) {
      expect(g.w, lessThanOrEqualTo(g.gap + .01));
    }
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
