import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/legacy.dart';
import 'package:land_native/core/model.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/core/dxf.dart';

void main() {
  test('مساحة مستطيل 10x20 = 200', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(10, 20));
    expect(p.area, closeTo(200, 1e-9));
  });

  test('التحريك والتدوير لا يغيران المساحة', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(10, 20));
    pr.move([p.id], 5, 7);
    pr.rotate90([p.id]);
    pr.rotateBy([p.id], 33, const P(1, 1));
    expect(p.area, closeTo(200, 1e-6));
  });

  test('تدوير 90 أربع مرات يعيد الشكل', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(10, 20));
    final before = p.pts.map((e) => e).toList();
    for (int i = 0; i < 4; i++) {
      pr.rotate90([p.id]);
    }
    for (int i = 0; i < 4; i++) {
      expect(p.pts[i].distTo(before[i]), lessThan(1e-6));
    }
  });

  test('الأرقام المعروضة ثابتة بعد سحب رأس', () {
    final pr = Project();
    final p = pr.addRect(const P(0, 0), const P(10, 20));
    pr.movePlotVertex(p, 2, const P(30, 40));
    expect(p.areaText, '200م²');
    expect(p.edgeText(0), '10م');
    expect(p.area, isNot(closeTo(200, 1e-6)));
  });

  test('التراجع والإعادة', () {
    final pr = Project();
    pr.pushUndo();
    pr.addRect(const P(0, 0), const P(5, 5));
    expect(pr.objs.length, 1);
    expect(pr.undo(), true);
    expect(pr.objs.length, 0);
    expect(pr.redo(), true);
    expect(pr.objs.length, 1);
  });

  test('JSON ذهاباً وإياباً', () {
    final pr = Project();
    pr.addGrid(const P(0, 0), 2, 3, 10, 20);
    pr.addSidewalk(pr.plots.map((e) => e.id), 3);
    pr.addRoad([const P(-20, -20), const P(60, -20)], 12, name: 'طريق');
    final s = pr.encode();
    final q = importProject(s);
    expect(q.objs.length, pr.objs.length);
    expect(q.blocks.length, 1);
  });

  test('تدوير الزاوية (fillet) يُنتج رؤوساً أكثر', () {
    final r = filletPoly(const [P(0, 0), P(20, 0), P(20, 20), P(0, 20)], 3, idx: [1]);
    expect(r.ok, true);
    expect(r.v!.length, greaterThan(4));
  });

  test('زاوية قائمة', () {
    final r = setCornerAngle(const [P(0, 0), P(20, 0), P(22, 20), P(0, 20)], 2, 90, 'vertex');
    expect(r.ok, true);
    expect(interiorAngle(r.v!, 2), closeTo(90, 1e-4));
  });

  test('offsetConvex يبعد الضلع بالمسافة المطلوبة', () {
    final h = offsetConvex(const [P(0, 0), P(10, 0), P(10, 10), P(0, 10)], 3);
    final b = boundsOf(h);
    expect(b.x0, closeTo(-3, 1e-9));
    expect(b.x1, closeTo(13, 1e-9));
  });

  test('بلوكان بينهما 10م وشارع 12م: يتحرك بلوك حتى 12م ويُضاف شارع وسطي', () {
    final pr = Project();
    final a = pr.addGrid(const P(0, 0), 1, 2, 10, 20);
    final b = pr.addGrid(const P(0, 30), 1, 2, 10, 20); // فاصل 10م
    final ids = [...a, ...b].map((e) => e.id).toList();
    final r = pr.roadAround(ids, 12, 0);
    expect(r.ok, true);
    // الفاصل الجديد 12م
    final aMax = a.map((p) => p.bounds.y1).reduce((x, y) => x > y ? x : y);
    final bMin = b.map((p) => p.bounds.y0).reduce((x, y) => x < y ? x : y);
    expect(bMin - aMax, closeTo(12, 1e-6));
    expect(r.v!.length, 2); // حلقة + شارع وسطي
  });

  test('استيراد ملف v2 قديم', () {
    const s = '{"v":2,"O":[{"k":"plot","ly":"PLOTS","id":1,"x":0,"y":0,"w":10,"h":20,"rot":0,"no":"1","s":{"a":"200m²","w":"10m","h":"20m"}}],"B":[],"L":[],"n":1}';
    final q = importProject(s);
    final p = q.plots.first;
    expect(p.area, closeTo(200, 1e-9));
    expect(p.edgeText(1), '20m');
  });

  test('DXF يحتوي ENTITIES و EOF', () {
    final pr = Project()..addRect(const P(0, 0), const P(5, 5));
    final d = projectToDxf(pr);
    expect(d.contains('ENTITIES'), true);
    expect(d.trim().endsWith('EOF'), true);
  });

  test('معايرة صورة', () {
    final pr = Project();
    final im = pr.addImage('k', '', 1.5, const P(0, 0), 10, 'x')!;
    final r = pr.calibrate(im, const P(0, 0), const P(5, 0), 10);
    expect(r.ok, true);
    expect(im.w, closeTo(20, 1e-9));
  });
}
