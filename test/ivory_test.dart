import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:land_native/core/geom.dart';
import 'package:land_native/core/model.dart';
import 'package:land_native/core/project.dart';
import 'package:land_native/render/ivory.dart';
import 'package:land_native/ui/dialogs.dart';

void main() {
  test('parseHexColor يقبل الصيغ المختلفة', () {
    expect(parseHexColor('#1D45A0'), 0xFF1D45A0);
    expect(parseHexColor('1d45a0'), 0xFF1D45A0);
    expect(parseHexColor('#fa0'), 0xFFFFAA00);
    expect(parseHexColor('0xFFEE00'), 0xFFFFEE00);
    expect(parseHexColor('#1D45A0FF'), 0xFF1D45A0);
    expect(parseHexColor('#١٢٣٤٥٦'), 0xFF123456);
    expect(parseHexColor('zzz'), isNull);
    expect(parseHexColor(''), isNull);
    expect(parseHexColor('#12345'), isNull);
  });

  test('فجوة خط وسط الشارع حول الاسم', () {
    final pts = [const P(0, 0), const P(100, 0)];
    final all = dashPolylines(pts, false, 2, 2);
    final gap = dashPolylines(pts, false, 2, 2, gapC: 50, gapHalf: 10);
    expect(gap.length, lessThan(all.length));
    for (final d in gap) {
      final xs = d.map((p) => p.x);
      final mn = xs.reduce((a, b) => a < b ? a : b), mx = xs.reduce((a, b) => a > b ? a : b);
      expect(mx <= 40 + 1e-6 || mn >= 60 - 1e-6, isTrue);
    }
  });

  test('موضع اسم الشارع: أطول مقطع ويُرفض إن لم يتسع', () {
    final r = Road(1, 'L', [const P(0, 0), const P(10, 0), const P(10, 60)], 8);
    final s = roadLabelSpot(r, 5)!;
    expect(s.pos.y, closeTo(30, 1e-9));
    expect(s.s, closeTo(40, 1e-9));
    expect(roadLabelSpot(r, 100), isNull);
  });

  test('ضبط الورقة: يختار مقياساً يتسع ويوسّط', () {
    final f = fitPage(const Box(0, 0, 200, 100), 420, 297);
    final mmw = f.scale / 1000;
    expect(200 / mmw, lessThanOrEqualTo(420 - 32));
    expect(100 / mmw, lessThanOrEqualTo(297 - 32));
    expect(kNiceScales.contains(f.scale), isTrue);
    final withPanel = fitPage(const Box(0, 0, 200, 100), 420, 297, panelMm: 62);
    expect(withPanel.scale, greaterThanOrEqualTo(f.scale));
  });

  test('roundPoly يزيد النقاط ويبقى داخل الصندوق', () {
    final sq = [const P(0, 0), const P(10, 0), const P(10, 10), const P(0, 10)];
    final r = roundPoly(sq, 2);
    expect(r.length, greaterThan(4));
    for (final p in r) {
      expect(p.x >= -1e-9 && p.x <= 10 + 1e-9 && p.y >= -1e-9 && p.y <= 10 + 1e-9, isTrue);
    }
  });

  test('الشجرة والنمط تُحفظ وتُقرأ', () {
    final pr = Project();
    pr.style = 'ivory';
    pr.dimScale = 2.0;
    pr.autoTrees = false;
    final t = pr.addTree(const P(5, 6), 2.5);
    final back = Project()..loadJson(jsonDecode(pr.encode()) as Map<String, dynamic>);
    expect(back.style, 'ivory');
    expect(back.dimScale, 2.0);
    expect(back.autoTrees, isFalse);
    final bt = back.objs.whereType<Tree>().single;
    expect(bt.id, t.id);
    expect(bt.c.x, 5);
    expect(bt.r, 2.5);
  });
}
