import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/blockfill.dart';
import 'package:land_native/core/geo.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/osm.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/roadtrace.dart';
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

  test('ربط جغرافي ذهاباً وإياباً', () {
    final g = GeoRef(lat: 24.7136, lng: 46.6753, wx: 10, wy: 20);
    final w = g.toWorld(g.mx0, g.my0);
    expect(w.x, closeTo(10, 1e-9));
    expect(w.y, closeTo(20, 1e-9));
    final p = g.toMerc(P(110, 20));
    expect(p.x - g.mx0, closeTo(100 / g.c, 1e-6));
    expect(GeoRef.parse('24.7136, 46.6753')!.$2, closeTo(46.6753, 1e-9));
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

  test('ربط جغرافي: من الإحداثيات وإليها', () {
    final g = GeoRef(lat: 33.3152, lng: 44.3661, wx: 0, wy: 0);
    final p = g.fromLatLng(33.3152, 44.3661);
    expect(p.x, closeTo(0, 1e-6));
    expect(p.y, closeTo(0, 1e-6));
    final q = g.fromLatLng(33.3162, 44.3671);
    final b = g.toLatLng(q);
    expect(b.$1, closeTo(33.3162, 1e-9));
    expect(b.$2, closeTo(44.3671, 1e-9));
    expect(q.y, lessThan(0)); // الشمال لأعلى (y سالب)
  });

  test('شوارع OSM: العرض من الوسوم أو حسب النوع', () {
    expect(osmWidth({'highway': 'residential'}).$1, 8);
    expect(osmWidth({'highway': 'residential'}).$2, false);
    expect(osmWidth({'highway': 'primary', 'width': '24 m'}).$1, 24);
    expect(osmWidth({'highway': 'primary', 'lanes': '4'}).$1, 14);
    expect(osmWidth({'highway': 'primary', 'width': '24'}, fixed: 12).$1, 12);
    final g = GeoRef(lat: 33.3152, lng: 44.3661, wx: 0, wy: 0);
    final j = {
      'elements': [
        {
          'type': 'way',
          'tags': {'highway': 'residential', 'name': 'x', 'width': '10'},
          'geometry': [
            {'lat': 33.3152, 'lon': 44.3661},
            {'lat': 33.3152, 'lon': 44.3671},
          ],
        },
        {'type': 'way', 'tags': {'building': 'yes'}, 'geometry': []},
      ],
    };
    final rs = osmRoadsFromJson(j, g);
    expect(rs.length, 1);
    expect(rs.first.w, 10);
    expect(rs.first.measured, true);
    expect(rs.first.pts.length, 2);
    expect(rs.first.pts[1].x, greaterThan(80)); // ≈ 93 م شرقاً
  });

  test('استخراج الشوارع من صورة: محور شارع أفقي وآخر عمودي', () {
    const w = 160, h = 160;
    final rgba = Uint8List(w * h * 4);
    for (int i = 0; i < w * h; i++) {
      rgba[i * 4] = 240;
      rgba[i * 4 + 1] = 240;
      rgba[i * 4 + 2] = 240;
      rgba[i * 4 + 3] = 255;
    }
    void paint(int x0, int x1, int y0, int y1) {
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          rgba[i] = 255;
          rgba[i + 1] = 255;
          rgba[i + 2] = 255;
        }
      }
    }

    paint(0, w, 30, 42); // أفقي، محوره y=36
    paint(70, 82, 0, h); // عمودي، محوره x=76
    final r = extractRoadPolylines({
      'rgba': rgba, 'w': w, 'h': h, 'r': 255, 'g': 255, 'b': 255, 'tol': 6,
      'close': 2, 'minLen': 20.0, 'spur': 10.0, 'simp': 1.0,
    });
    expect(r.isNotEmpty, true);
    bool horiz = false, vert = false;
    for (final f in r) {
      double minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9;
      for (int i = 0; i + 1 < f.length; i += 2) {
        minX = f[i] < minX ? f[i] : minX;
        maxX = f[i] > maxX ? f[i] : maxX;
        minY = f[i + 1] < minY ? f[i + 1] : minY;
        maxY = f[i + 1] > maxY ? f[i + 1] : maxY;
      }
      if (maxX - minX > 50 && maxY - minY < 3 && (minY - 36).abs() < 2.5) horiz = true;
      if (maxY - minY > 50 && maxX - minX < 3 && (minX - 76).abs() < 2.5) vert = true;
    }
    expect(horiz, true);
    expect(vert, true);
  });
}
