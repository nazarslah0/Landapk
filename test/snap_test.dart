import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/model.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/snap_engine.dart';
import 'package:land_native/core/spatial.dart';

Features shifted(Features f, P d) {
  final o = Features();
  for (final p in f.pts) {
    o.pts.add(p + d);
  }
  for (final s in f.segs) {
    o.segs.add([s[0] + d, s[1] + d]);
  }
  return o;
}

/// يحرّك [ids] بإزاحة خام ويطبق الالتقاط، ويعيد النتيجة.
SnapResult run(Project pr, Set<int> ids, P raw, {SnapSettings? s, double k = 10}) {
  final st = s ?? SnapSettings();
  final eng = SnapEngine.build(pr, st, k, ids);
  final f = shifted(SnapEngine.featuresOf(pr, ids), raw);
  return eng.snapMove(f);
}

void applyMove(Project pr, Set<int> ids, P d) => pr.move(ids, d.x, d.y);

void main() {
  late Project pr;
  late Plot a, b;
  setUp(() {
    pr = Project();
    a = pr.addRect(const P(0, 0), const P(10, 20));
    b = pr.addRect(const P(20, 0), const P(30, 20));
  });

  test('1) رأس إلى رأس: التطابق الدقيق بلا فجوة ولا تداخل', () {
    final raw = const P(-9.7, 0.2);
    final r = run(pr, {b.id}, raw);
    expect(r.kind, SnapKind.vertex);
    applyMove(pr, {b.id}, raw + r.t);
    expect(b.pts[0].distTo(const P(10, 0)), lessThan(1e-9));
    expect(b.pts[3].distTo(const P(10, 20)), lessThan(1e-9));
    expect(plotsGap(a.pts, b.pts), lessThan(1e-9));
    expect(plotsOverlap(a.pts, b.pts), false);
  });

  test('2) ضلع إلى ضلع: ينزلق ويلتصق بدون التقاط رؤوس', () {
    final raw = const P(-9.5, 5); // الضلع الأيسر لـ b عند x=10.5
    final r = run(pr, {b.id}, raw);
    expect(r.kind, SnapKind.edgeEdge);
    expect(r.t.x, closeTo(-0.5, 1e-9));
    expect(r.t.y, closeTo(0, 1e-9));
    applyMove(pr, {b.id}, raw + r.t);
    expect(b.pts[0].x, closeTo(10, 1e-9));
    expect(plotsOverlap(a.pts, b.pts), false);
  });

  test('3) رأس إلى ضلع', () {
    // مثلث ثابت ورأس متحرك قرب ضلعه المائل
    final pr2 = Project();
    pr2.addPlot(const [P(0, 0), P(20, 0), P(0, 20)]);
    final m = pr2.addPlot(const [P(30, 30), P(40, 30), P(40, 40), P(30, 40)]);
    // ضع رأس m الأول قرب الوتر: نقطة (10,10) على الوتر
    final raw = const P(-19.8 + 0, -19.7); // (30,30)->(10.2,10.3)
    final r = run(pr2, {m.id}, raw);
    expect(r.kind == SnapKind.edge || r.kind == SnapKind.mid, true);
    applyMove(pr2, {m.id}, raw + r.t);
    // الرأس يقع الآن على الوتر x+y=20
    expect(m.pts[0].x + m.pts[0].y, closeTo(20, 1e-6));
  });

  test('4) تحريك مجموعة قطع معاً', () {
    final c = pr.addRect(const P(30, 0), const P(40, 20));
    final raw = const P(-9.8, 0.1); // b عند x=10.2 ، c يتبعه
    final r = run(pr, {b.id, c.id}, raw);
    expect(r.kind, SnapKind.vertex);
    applyMove(pr, {b.id, c.id}, raw + r.t);
    expect(b.pts[0].distTo(const P(10, 0)), lessThan(1e-9));
    expect(c.pts[0].x, closeTo(20, 1e-9)); // بقي ملاصقاً لـ b
    expect(plotsOverlap(b.pts, c.pts), false);
  });

  test('5) نطاق الالتقاط ثابت على الشاشة: لا التقاط عند التكبير الشديد', () {
    final raw = const P(-9.7, 0.2);
    expect(run(pr, {b.id}, raw, k: 10).kind, isNot(SnapKind.none)); // tol=1.4م
    expect(run(pr, {b.id}, raw, k: 100).kind, SnapKind.none); // tol=0.14م
    // عند تكبير 100 يلتقط إن اقتربنا أكثر من 0.14م
    expect(run(pr, {b.id}, const P(-9.95, 0.05), k: 100).kind, isNot(SnapKind.none));
  });

  test('6) لا التقاط مع العناصر المحددة نفسها', () {
    final pr2 = Project();
    final m = pr2.addRect(const P(0, 0), const P(10, 20));
    final r = run(pr2, {m.id}, const P(0.2, 0.1));
    expect(r.kind, SnapKind.none);
  });

  test('7) الالتقاط مع الشوارع (حافة الشارع) وتعطيله', () {
    final pr2 = Project();
    pr2.addRoad(const [P(-10, 30), P(60, 30)], 12); // حافتاه y=24 و y=36
    final m = pr2.addRect(const P(0, 0), const P(10, 20));
    final raw = const P(0, 3.6); // أسفل القطعة عند y=23.6
    final r = run(pr2, {m.id}, raw);
    expect(r.kind, SnapKind.edgeEdge);
    expect(r.t.y, closeTo(0.4, 1e-9));
    final s = SnapSettings()..roads = false;
    expect(run(pr2, {m.id}, raw, s: s).kind, SnapKind.none);
  });

  test('8) الالتقاط مع حدود الأرصفة', () {
    final pr2 = Project();
    final p = pr2.addRect(const P(0, 0), const P(10, 20));
    pr2.addSidewalk([p.id], 3); // الحد الخارجي x=13
    final m = pr2.addRect(const P(30, 5), const P(40, 25));
    final raw = const P(-16.6, 0); // يسار m عند x=13.4
    final r = run(pr2, {m.id}, raw);
    expect(r.kind, SnapKind.edgeEdge);
    expect(r.t.x, closeTo(-0.4, 1e-9));
  });

  test('9) إيقاف المغناطيس', () {
    final s = SnapSettings()..enabled = false;
    expect(run(pr, {b.id}, const P(-9.7, 0.2), s: s).kind, SnapKind.none);
  });

  test('10) تعدد الأهداف القريبة: يختار الأقرب', () {
    final pr2 = Project();
    pr2.addRect(const P(0, 0), const P(10, 20));
    pr2.addRect(const P(10.8, 0), const P(20, 20));
    final eng = SnapEngine.build(pr2, SnapSettings(), 10, {});
    final r = eng.snapPointAt(const P(10.2, 0.1));
    expect(r.mark!.distTo(const P(10, 0)), lessThan(1e-9));
    expect(r.kind, SnapKind.vertex);
  });

  test('11) تقاطع، عمودي، امتداد، شبكة (نقطة مفردة)', () {
    final p1 = Project();
    p1.addLine(const [P(0, 0), P(10, 10)]);
    p1.addLine(const [P(0, 10), P(10, 0)]);
    var e = SnapEngine.build(p1, SnapSettings(), 10, {});
    var r = e.snapPointAt(const P(5.1, 4.9));
    expect(r.kind, SnapKind.intersection);
    expect(r.mark!.distTo(const P(5, 5)), lessThan(1e-9));

    final p2 = Project()..addLine(const [P(0, 0), P(20, 0)]);
    e = SnapEngine.build(p2, SnapSettings(), 10, {});
    r = e.snapPointAt(const P(5.2, 0.3), from: const P(5, 10));
    expect(r.kind, SnapKind.perpendicular);
    expect(r.mark!.distTo(const P(5, 0)), lessThan(1e-9));

    final p3 = Project()..addLine(const [P(0, 0), P(10, 0)]);
    e = SnapEngine.build(p3, SnapSettings(), 10, {});
    r = e.snapPointAt(const P(13, 0.2));
    expect(r.kind, SnapKind.extension);

    final p4 = Project();
    e = SnapEngine.build(p4, SnapSettings(), 10, {});
    r = e.snapPointAt(const P(3.2, 4.9));
    expect(r.kind, SnapKind.grid);
    expect((const P(3.2, 4.9) + r.t).distTo(const P(3, 5)), lessThan(1e-9));
  });

  test('12) الشوارع: التقاط طرف شارع بطرف شارع آخر', () {
    final pr2 = Project();
    pr2.addRoad(const [P(0, 0), P(50, 0)], 12);
    final r2 = pr2.addRoad(const [P(51, 0.5), P(51, 40)], 12);
    final raw = const P(0, 0);
    final r = run(pr2, {r2.id}, raw);
    expect(r.kind, SnapKind.vertex);
    applyMove(pr2, {r2.id}, raw + r.t);
    expect(r2.pts[0].distTo(const P(50, 0)), lessThan(1e-9));
  });

  test('الفهرس المكاني', () {
    final si = SpatialIndex<int>(5);
    si.insert(1, const Box(0, 0, 1, 1));
    si.insert(2, const Box(100, 100, 101, 101));
    expect(si.query(const Box(-1, -1, 2, 2)), contains(1));
    expect(si.query(const Box(-1, -1, 2, 2)), isNot(contains(2)));
  });

  test('التداخل والفجوة', () {
    const x = [P(0, 0), P(10, 0), P(10, 10), P(0, 10)];
    const y = [P(5, 5), P(15, 5), P(15, 15), P(5, 15)];
    const z = [P(10, 0), P(20, 0), P(20, 10), P(10, 10)];
    expect(plotsOverlap(x, y), true);
    expect(plotsOverlap(x, z), false); // تماس فقط
    expect(plotsGap(x, z), 0);
  });

  test('أداء: 1000 قطعة وسحب مستمر', () {
    final pr2 = Project();
    pr2.addGrid(const P(0, 0), 25, 40, 10, 20);
    final m = pr2.addRect(const P(1000, 0), const P(1010, 20));
    final sw = Stopwatch()..start();
    final eng = SnapEngine.build(pr2, SnapSettings(), 5, {m.id});
    final f0 = SnapEngine.featuresOf(pr2, {m.id});
    for (int i = 0; i < 300; i++) {
      eng.snapMove(shifted(f0, P(-900.0 - i * .3, 100.0 + i * .5)));
    }
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(3000));
  });
}
