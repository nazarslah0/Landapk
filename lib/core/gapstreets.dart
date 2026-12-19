// شوارع بين البلوكات: تملأ كل فراغ بين البلوكات بشارع بعرض المسافة المتاحة فعلاً (ولو ضاقت)،
// والبلوكات تبقى ثابتة. الفكرة:
// 1) تدوير المخطط على الاتجاه السائد للبلوكات وأخذ مستطيل لكل بلوك.
// 2) شبكة مضغوطة من كل حواف البلوكات، وإيجاد كل المستطيلات الفارغة العظمى بين البلوكات.
// 3) اختيار الأرفع أولاً بحيث يُغطّى كل الفراغ، ثم تحويل كل مستطيل إلى شارع (محور وعرض).
// 4) الرصيف يصغر تلقائياً في الفراغات الضيقة حتى يبقى للشارع حدّه الأدنى.
import 'dart:math' as m;
import 'dart:typed_data';
import 'geom.dart';

class GapRoad {
  final P a, b;
  final double w; // عرض الشارع بعد طرح الأرصفة
  final double gap; // الفراغ الكلي بين البلوكين
  const GapRoad(this.a, this.b, this.w, this.gap);
}

class GapResult {
  final List<GapRoad> roads;
  final List<double> sidewalk; // عرض الرصيف لكل بلوك (بنفس ترتيب المدخلات)
  final String? error;
  const GapResult(this.roads, this.sidewalk, [this.error]);
  const GapResult.fail(String e)
      : roads = const [],
        sidewalk = const [],
        error = e;
}

class _Cand {
  final int i0, i1, j0, j1;
  final double x0, x1, y0, y1, s, l;
  final bool horiz;
  final List<int> tSide = [], tBlock = []; // 0 يسار،1 يمين،2 أعلى،3 أسفل
  _Cand(this.i0, this.i1, this.j0, this.j1, this.x0, this.x1, this.y0, this.y1, this.s, this.l, this.horiz);
}

/// blocks: مضلع محدّب (زوايا) لكل بلوك. outer: عرض شارع خارجي حول الكل (0 = بلا).
GapResult buildGapStreets(
  List<List<P>> blocks, {
  double sidewalk = 3,
  double minRoad = 3,
  double minGap = 2.5,
  double outer = 0,
  double? angle,
}) {
  if (blocks.length < 2 && outer <= 0) return const GapResult.fail('يلزم بلوكان على الأقل');
  const snap = .1;
  // 1) الاتجاه السائد
  double th = angle ?? 0;
  if (angle == null) {
    double sn = 0, cs = 0;
    for (final b in blocks) {
      for (int i = 0; i < b.length; i++) {
        final d = b[(i + 1) % b.length] - b[i];
        final len = d.len;
        if (len < 1e-6) continue;
        final a = m.atan2(d.y, d.x);
        sn += len * m.sin(4 * a);
        cs += len * m.cos(4 * a);
      }
    }
    th = (sn == 0 && cs == 0) ? 0 : m.atan2(sn, cs) / 4;
  }
  final ct = m.cos(th), st = m.sin(th);
  P fwd(P p) => P(p.x * ct + p.y * st, -p.x * st + p.y * ct);
  P back(double x, double y) => P(x * ct - y * st, x * st + y * ct);
  final bx = <List<double>>[];
  for (final b in blocks) {
    double x0 = 1e18, y0 = 1e18, x1 = -1e18, y1 = -1e18;
    for (final p in b) {
      final q = fwd(p);
      x0 = m.min(x0, q.x);
      y0 = m.min(y0, q.y);
      x1 = m.max(x1, q.x);
      y1 = m.max(y1, q.y);
    }
    bx.add([x0, y0, x1, y1]);
  }
  double ax0 = 1e18, ay0 = 1e18, ax1 = -1e18, ay1 = -1e18;
  for (final b in bx) {
    ax0 = m.min(ax0, b[0]);
    ay0 = m.min(ay0, b[1]);
    ax1 = m.max(ax1, b[2]);
    ay1 = m.max(ay1, b[3]);
  }
  ax0 -= outer;
  ay0 -= outer;
  ax1 += outer;
  ay1 += outer;
  // 2) الشبكة المضغوطة
  List<double> uniq(List<double> v) {
    v.sort();
    final o = <double>[];
    for (final e in v) {
      if (o.isEmpty || e - o.last > snap) o.add(e);
    }
    return o;
  }

  final xs = uniq([ax0, ax1, for (final b in bx) ...[b[0], b[2]]]);
  final ys = uniq([ay0, ay1, for (final b in bx) ...[b[1], b[3]]]);
  final nx = xs.length - 1, ny = ys.length - 1;
  if (nx < 1 || ny < 1) return const GapResult.fail('لا يوجد فراغ بين البلوكات');
  if (nx > 80 || ny > 80) return const GapResult.fail('عدد البلوكات كبير جداً');
  final blocked = Uint8List(nx * ny);
  for (int j = 0; j < ny; j++) {
    for (int i = 0; i < nx; i++) {
      final cx = (xs[i] + xs[i + 1]) / 2, cy = (ys[j] + ys[j + 1]) / 2;
      for (final b in bx) {
        if (b[0] <= cx && cx <= b[2] && b[1] <= cy && cy <= b[3]) {
          blocked[j * nx + i] = 1;
          break;
        }
      }
    }
  }
  final pre = Int32List((nx + 1) * (ny + 1));
  for (int j = 0; j < ny; j++) {
    for (int i = 0; i < nx; i++) {
      pre[(j + 1) * (nx + 1) + i + 1] =
          pre[j * (nx + 1) + i + 1] + pre[(j + 1) * (nx + 1) + i] - pre[j * (nx + 1) + i] + blocked[j * nx + i];
    }
  }
  int cnt(int i0, int i1, int j0, int j1) =>
      pre[(j1 + 1) * (nx + 1) + i1 + 1] - pre[j0 * (nx + 1) + i1 + 1] - pre[(j1 + 1) * (nx + 1) + i0] + pre[j0 * (nx + 1) + i0];

  // 3) كل المستطيلات الفارغة العظمى
  double adj(int i0, int i1, int j0, int j1, int side) {
    double tot = 0;
    if (side == 2) {
      if (j0 == 0) return 0;
      for (int i = i0; i <= i1; i++) {
        if (blocked[(j0 - 1) * nx + i] == 1) tot += xs[i + 1] - xs[i];
      }
    } else if (side == 3) {
      if (j1 == ny - 1) return 0;
      for (int i = i0; i <= i1; i++) {
        if (blocked[(j1 + 1) * nx + i] == 1) tot += xs[i + 1] - xs[i];
      }
    } else if (side == 0) {
      if (i0 == 0) return 0;
      for (int j = j0; j <= j1; j++) {
        if (blocked[j * nx + i0 - 1] == 1) tot += ys[j + 1] - ys[j];
      }
    } else {
      if (i1 == nx - 1) return 0;
      for (int j = j0; j <= j1; j++) {
        if (blocked[j * nx + i1 + 1] == 1) tot += ys[j + 1] - ys[j];
      }
    }
    return tot;
  }

  final good = <_Cand>[];
  for (int j0 = 0; j0 < ny; j0++) {
    for (int j1 = j0; j1 < ny; j1++) {
      for (int i0 = 0; i0 < nx; i0++) {
        if (cnt(i0, i0, j0, j1) > 0) continue;
        for (int i1 = i0; i1 < nx; i1++) {
          if (cnt(i0, i1, j0, j1) > 0) break;
          if (i0 > 0 && cnt(i0 - 1, i0 - 1, j0, j1) == 0) continue;
          if (i1 < nx - 1 && cnt(i1 + 1, i1 + 1, j0, j1) == 0) continue;
          if (j0 > 0 && cnt(i0, i1, j0 - 1, j0 - 1) == 0) continue;
          if (j1 < ny - 1 && cnt(i0, i1, j1 + 1, j1 + 1) == 0) continue;
          final x0 = xs[i0], x1 = xs[i1 + 1], y0 = ys[j0], y1 = ys[j1 + 1];
          final w = x1 - x0, h = y1 - y0;
          final s = m.min(w, h), l = m.max(w, h);
          if (s < minGap) continue;
          final horiz = w >= h;
          if (outer <= 0) {
            final a = horiz ? adj(i0, i1, j0, j1, 2) : adj(i0, i1, j0, j1, 0);
            final b = horiz ? adj(i0, i1, j0, j1, 3) : adj(i0, i1, j0, j1, 1);
            if (a < .25 * l || b < .25 * l) continue; // شريط حافة وليس شارعاً بين بلوكين
          }
          good.add(_Cand(i0, i1, j0, j1, x0, x1, y0, y1, s, l, horiz));
        }
      }
    }
  }
  // 4) اختيار الأرفع أولاً مع تغطية كل الفراغ
  good.sort((a, b) {
    final c = a.s.compareTo(b.s);
    return c != 0 ? c : b.l.compareTo(a.l);
  });
  final covered = Uint8List(nx * ny);
  final chosen = <_Cand>[];
  for (final g in good) {
    double unc = 0;
    for (int j = g.j0; j <= g.j1; j++) {
      for (int i = g.i0; i <= g.i1; i++) {
        if (covered[j * nx + i] == 0) unc += (xs[i + 1] - xs[i]) * (ys[j + 1] - ys[j]);
      }
    }
    if (unc < m.max(minGap * minGap, .25 * g.s * g.s)) continue;
    for (int j = g.j0; j <= g.j1; j++) {
      for (int i = g.i0; i <= g.i1; i++) {
        covered[j * nx + i] = 1;
      }
    }
    chosen.add(g);
  }
  // 5) الأرصفة: تصغر بقدر ضيق الفراغ المجاور
  final tol = snap * 2 + 1e-6;
  final sw = List<double>.filled(bx.length, sidewalk);
  for (final g in chosen) {
    for (int k = 0; k < bx.length; k++) {
      final b = bx[k];
      final ox = m.min(g.x1, b[2]) - m.max(g.x0, b[0]);
      final oy = m.min(g.y1, b[3]) - m.max(g.y0, b[1]);
      if ((b[0] - g.x1).abs() <= tol && oy > snap) {
        g.tSide.add(1);
        g.tBlock.add(k);
      }
      if ((b[2] - g.x0).abs() <= tol && oy > snap) {
        g.tSide.add(0);
        g.tBlock.add(k);
      }
      if ((b[1] - g.y1).abs() <= tol && ox > snap) {
        g.tSide.add(3);
        g.tBlock.add(k);
      }
      if ((b[3] - g.y0).abs() <= tol && ox > snap) {
        g.tSide.add(2);
        g.tBlock.add(k);
      }
    }
    final cap = m.max(0.0, (g.s - minRoad) / 2);
    for (final k in g.tBlock) {
      sw[k] = m.min(sw[k], cap);
    }
  }
  // 6) الشوارع
  final roads = <GapRoad>[];
  for (final g in chosen) {
    final s = [0.0, 0.0, 0.0, 0.0];
    for (int t = 0; t < g.tSide.length; t++) {
      s[g.tSide[t]] = m.max(s[g.tSide[t]], sw[g.tBlock[t]]);
    }
    if (g.horiz) {
      final ya = g.y0 + s[2], yb = g.y1 - s[3];
      if (yb - ya <= .5) continue;
      final cy = (ya + yb) / 2;
      roads.add(GapRoad(back(g.x0, cy), back(g.x1, cy), yb - ya, g.s));
    } else {
      final xa = g.x0 + s[0], xb = g.x1 - s[1];
      if (xb - xa <= .5) continue;
      final cx = (xa + xb) / 2;
      roads.add(GapRoad(back(cx, g.y0), back(cx, g.y1), xb - xa, g.s));
    }
  }
  if (roads.isEmpty) return const GapResult.fail('لم يُعثر على فراغات بين البلوكات');
  return GapResult(roads, sw);
}
