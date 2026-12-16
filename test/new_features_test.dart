import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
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
}
