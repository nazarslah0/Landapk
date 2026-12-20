import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/splitdraw.dart';

double side(List<P> q, int i) => q[i].distTo(q[(i + 1) % q.length]);
double restSum(SplitDrawResult r) => r.rest.fold(0.0, (s, p) => s + polyArea(p));

void main() {
  final plot = <P>[const P(0, 0), const P(50, 0), const P(50, 50), const P(0, 50)]; // 2500 م²
  final sketch = <P>[const P(0, 0), const P(10, 0), const P(10, 20), const P(0, 20)]; // رسم تقريبي 10×20 عند الزاوية

  test('مساحة + عرض واحد: يُحسب العمق ويبقى المستطيل مستطيلاً', () {
    final r = splitByDrawing(plot, sketch, area: 300, side1: 0, len1: 12);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(300, 1e-6));
    expect(side(r.piece, 0), closeTo(12, 1e-6));
    expect(side(r.piece, 1), closeTo(25, 1e-6));
    expect(r.rest.length, 1);
    expect(restSum(r), closeTo(2200, 1e-4));
  });

  test('ضلعان + مساحة متوافقة = مستطيل تام', () {
    final r = splitByDrawing(plot, sketch, area: 300, side1: 0, len1: 12, side2: 3, len2: 25);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(300, 1e-6));
    expect(side(r.piece, 0), closeTo(12, 1e-6));
    expect(side(r.piece, 3), closeTo(25, 1e-6));
    expect(side(r.piece, 1), closeTo(25, 1e-6));
    expect(side(r.piece, 2), closeTo(12, 1e-6));
  });

  test('ضلعان + مساحة أكبر = شبه منحرف يحقق المساحة والضلعين', () {
    final r = splitByDrawing(plot, sketch, area: 320, side1: 0, len1: 12, side2: 3, len2: 25);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(320, 1e-6));
    expect(side(r.piece, 0), closeTo(12, 1e-6));
    expect(side(r.piece, 3), closeTo(25, 1e-6));
    expect(side(r.piece, 1), closeTo(28.3333, 1e-3));
    expect(restSum(r), closeTo(2180, 1e-4));
  });

  test('ضلعان متقابلان: يُحسب العمق', () {
    final r = splitByDrawing(plot, sketch, area: 300, side1: 0, len1: 12, side2: 2, len2: 12);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(300, 1e-6));
    expect(side(r.piece, 0), closeTo(12, 1e-6));
    expect(side(r.piece, 2), closeTo(12, 1e-6));
    expect(side(r.piece, 1), closeTo(25, 1e-6));
  });

  test('نقطة التثبيت: بداية / نهاية / وسط', () {
    final sk = <P>[const P(20, 0), const P(30, 0), const P(30, 20), const P(20, 20)];
    double minX(List<P> q) => q.map((e) => e.x).reduce((a, b) => a < b ? a : b);
    double maxX(List<P> q) => q.map((e) => e.x).reduce((a, b) => a > b ? a : b);
    final s = splitByDrawing(plot, sk, area: 300, side1: 0, len1: 12, anchor: 'start');
    final e = splitByDrawing(plot, sk, area: 300, side1: 0, len1: 12, anchor: 'end');
    final c = splitByDrawing(plot, sk, area: 300, side1: 0, len1: 12, anchor: 'mid');
    expect(s.error, isNull);
    expect(e.error, isNull);
    expect(c.error, isNull);
    expect(minX(s.piece), closeTo(20, 1e-6));
    expect(maxX(s.piece), closeTo(32, 1e-6));
    expect(minX(e.piece), closeTo(18, 1e-6));
    expect(maxX(e.piece), closeTo(30, 1e-6));
    expect(minX(c.piece), closeTo(19, 1e-6));
    expect(maxX(c.piece), closeTo(31, 1e-6));
    expect(polyArea(c.piece), closeTo(300, 1e-6));
  });

  test('بلا أضلاع معلومة: تحجيم متجانس عند الزاوية', () {
    final r = splitByDrawing(plot, sketch, area: 300);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(300, 1e-6));
    expect(side(r.piece, 1) / side(r.piece, 0), closeTo(2, 1e-6)); // نفس نسبة الرسم
  });

  test('مثلث بضلعين معلومين', () {
    final tri = <P>[const P(0, 0), const P(10, 0), const P(0, 10)];
    final r = splitByDrawing(plot, tri, area: 40, side1: 0, len1: 10, side2: 2, len2: 10);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(40, 1e-6));
    expect(side(r.piece, 0), closeTo(10, 1e-6));
    expect(side(r.piece, 2), closeTo(10, 1e-6));
    final big = splitByDrawing(plot, tri, area: 400, side1: 0, len1: 10, side2: 2, len2: 10);
    expect(big.error, isNotNull); // أكبر مساحة ممكنة 50
  });

  test('قطعة تعبر الأرض كلها: الباقي قطعتان', () {
    final strip = <P>[const P(0, 20), const P(50, 20), const P(50, 26), const P(0, 26)];
    final r = splitByDrawing(plot, strip, area: 300, side1: 0, len1: 50);
    expect(r.error, isNull);
    expect(r.rest.length, 2);
    expect(polyArea(r.rest[0]), closeTo(1200, 1e-4));
    expect(polyArea(r.rest[1]), closeTo(1000, 1e-4));
  });

  test('أرض بجانب مائل: الرأس يبقى ملاصقاً للحد', () {
    final sl = <P>[const P(0, 0), const P(50, 0), const P(46, 50), const P(0, 50)]; // 2400 م²
    final sk = <P>[const P(50, 0), const P(38, 0), const P(38, 25), const P(48, 25)];
    final r = splitByDrawing(sl, sk, area: 300, side1: 0, len1: 12);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(300, 1e-6));
    expect(side(r.piece, 0), closeTo(12, 1e-6));
    final v = r.piece[3];
    // الحد المائل: x = 50 − 4y/50
    expect(v.x, closeTo(50 - 4 * v.y / 50, 1e-6));
    expect(restSum(r), closeTo(2100, 1e-4));
  });

  test('أرض غير محدبة (L): الباقي صحيح', () {
    final l = <P>[const P(0, 0), const P(40, 0), const P(40, 20), const P(20, 20), const P(20, 40), const P(0, 40)]; // 1200
    final sk = <P>[const P(20, 20), const P(30, 20), const P(30, 10), const P(20, 10)];
    final r = splitByDrawing(l, sk, area: 150);
    expect(r.error, isNull);
    expect(polyArea(r.piece), closeTo(150, 1e-6));
    expect(restSum(r), closeTo(1050, 1e-4));
  });

  test('أخطاء مفهومة: خارج الأرض / لا يلامس الحد / مدخلات غير صالحة', () {
    expect(splitByDrawing(plot, sketch, area: 300, side1: 0, len1: 60).error, isNotNull);
    final inner = <P>[const P(10, 10), const P(20, 10), const P(20, 20), const P(10, 20)];
    expect(splitByDrawing(plot, inner, area: 100).error, isNotNull);
    expect(splitByDrawing(plot, sketch, area: 0).error, isNotNull);
    expect(splitByDrawing(plot, sketch.sublist(0, 2), area: 100).error, isNotNull);
    expect(splitByDrawing(plot, sketch, area: 300, side1: 0, len1: 12, side2: 0, len2: 5).error, isNotNull);
  });

  test('المساحة الكلية محفوظة لعروض مختلفة', () {
    for (double w = 8; w <= 20; w += 1) {
      final r = splitByDrawing(plot, sketch, area: 250, side1: 0, len1: w);
      expect(r.error, isNull, reason: 'w=$w');
      expect(polyArea(r.piece), closeTo(250, 1e-6));
      expect(side(r.piece, 0), closeTo(w, 1e-6));
      expect(polyArea(r.piece) + restSum(r), closeTo(2500, 1e-4));
    }
  });
}
