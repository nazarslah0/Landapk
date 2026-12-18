// تعبئة بلوك بنقرة: يكتشف المنطقة المغلقة حول نقطة النقر (بين الشوارع والخطوط وحدود الأراضي المضلعة)
// ثم يقسّمها إلى (صفوف × أعمدة) قطعة بحيث تلتصق الحواف الخارجية بحدود البلوك بالضبط
// (حتى لو كان الشارع مائلاً) فلا يبقى أي فراغ. القطع الوسطى بالأبعاد المطلوبة والزائد يُوزّع على قطع الأطراف.
import 'dart:math' as m;
import 'dart:typed_data';
import 'geom.dart';
import 'model.dart';
import 'project.dart';

class FillResult {
  final List<List<P>> plots;
  final double angleDeg; // اتجاه محور الأعمدة
  final String? error;
  FillResult(this.plots, this.angleDeg) : error = null;
  FillResult.err(String e)
      : plots = const [],
        angleDeg = 0,
        error = e;
}

class _Bar {
  final double ax, ay, bx, by, hw;
  const _Bar(this.ax, this.ay, this.bx, this.by, this.hw);
}

void _mark(Uint8List g, int n, double ox, double oy, double step, P a, P b, double hw) {
  final minx = m.min(a.x, b.x) - hw, maxx = m.max(a.x, b.x) + hw;
  final miny = m.min(a.y, b.y) - hw, maxy = m.max(a.y, b.y) + hw;
  if (maxx < ox || minx > ox + n * step || maxy < oy || miny > oy + n * step) return;
  final ix0 = ((minx - ox) / step).floor().clamp(0, n - 1).toInt(), ix1 = ((maxx - ox) / step).ceil().clamp(0, n - 1).toInt();
  final iy0 = ((miny - oy) / step).floor().clamp(0, n - 1).toInt(), iy1 = ((maxy - oy) / step).ceil().clamp(0, n - 1).toInt();
  final dx = b.x - a.x, dy = b.y - a.y;
  final len2 = dx * dx + dy * dy;
  final hw2 = hw * hw;
  for (int iy = iy0; iy <= iy1; iy++) {
    final cy = oy + (iy + .5) * step;
    for (int ix = ix0; ix <= ix1; ix++) {
      final cx = ox + (ix + .5) * step;
      double t = len2 < 1e-12 ? 0 : ((cx - a.x) * dx + (cy - a.y) * dy) / len2;
      t = t < 0 ? 0 : (t > 1 ? 1 : t);
      final px = a.x + dx * t - cx, py = a.y + dy * t - cy;
      if (px * px + py * py <= hw2) g[iy * n + ix] = 1;
    }
  }
}

/// أول مسافة t (> 0) يدخل فيها الشعاع (o + t·d، d وحدة) إلى أي عائق، أو null إن لم يصطدم.
double? _ray(double ox, double oy, double dx, double dy, List<_Bar> bars) {
  double best = 1e18;
  for (final b in bars) {
    final sx = b.bx - b.ax, sy = b.by - b.ay;
    final ln = m.sqrt(sx * sx + sy * sy);
    final ex = ln < 1e-9 ? 1.0 : sx / ln, ey = ln < 1e-9 ? 0.0 : sy / ln;
    final nx = -ey, ny = ex;
    final den = nx * dx + ny * dy;
    if (den.abs() > 1e-12) {
      for (final sg in const [-1.0, 1.0]) {
        final t = (sg * b.hw - (nx * (ox - b.ax) + ny * (oy - b.ay))) / den;
        if (t >= 1e-9 && t < best) {
          final s = (ox + t * dx - b.ax) * ex + (oy + t * dy - b.ay) * ey;
          if (s >= -1e-9 && s <= ln + 1e-9) best = t;
        }
      }
    }
    if (b.hw > 1e-9) {
      for (int k = 0; k < 2; k++) {
        final cx = k == 0 ? b.ax : b.bx, cy = k == 0 ? b.ay : b.by;
        final fx = ox - cx, fy = oy - cy;
        final bq = dx * fx + dy * fy;
        final cq = fx * fx + fy * fy - b.hw * b.hw;
        final disc = bq * bq - cq;
        if (disc >= 0) {
          final t = -bq - m.sqrt(disc);
          if (t >= 1e-9 && t < best) best = t;
        }
      }
    }
  }
  return best < 500 ? best : null;
}

P? _lineInt(P p1, P p2, P p3, P p4) {
  final d = (p2.x - p1.x) * (p4.y - p3.y) - (p2.y - p1.y) * (p4.x - p3.x);
  if (d.abs() < 1e-9) return null;
  final t = ((p3.x - p1.x) * (p4.y - p3.y) - (p3.y - p1.y) * (p4.x - p3.x)) / d;
  return P(p1.x + t * (p2.x - p1.x), p1.y + t * (p2.y - p1.y));
}

/// مواضع الخطوط الفاصلة الداخلية (1..n-1) بين a و b: الوسط بالمقاس s والزائد يذهب لقطع الأطراف.
List<double> _axisLines(int n, double a, double b, double s) {
  final out = List<double>.filled(n + 1, 0);
  if (n <= 1) return out;
  final dd = b - a;
  var e = (dd - (n - 2) * s) / 2;
  var step = s;
  if (e < 0.2 * s) {
    e = dd / n;
    step = dd / n;
  }
  for (int i = 1; i < n; i++) {
    out[i] = a + e + (i - 1) * step;
  }
  return out;
}

FillResult fillBlock(Project pr, P tap,
    {required double w,
    required double l,
    required int rows,
    required int cols,
    int? count,
    double margin = 0,
    bool wAlongLong = true,
    double window = 400,
    double step = .25,
    int maxPlots = 3000}) {
  if (w <= 0 || l <= 0) return FillResult.err('الطول والعرض يجب أن يكونا أكبر من صفر');
  if (rows < 1 || cols < 1) return FillResult.err('عدد الصفوف والأعمدة يجب أن يكون 1 على الأقل');
  if (rows * cols > maxPlots) return FillResult.err('عدد القطع كبير جداً (${rows * cols})');
  final n = (window / step).round();
  final ox = tap.x - window / 2, oy = tap.y - window / 2;
  final grid = Uint8List(n * n);
  final bars = <_Bar>[];
  void poly(List<P> pts, bool closed, double hwExact, double hwRaster) {
    if (pts.length < 2) return;
    final cnt = closed ? pts.length : pts.length - 1;
    for (int i = 0; i < cnt; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      bars.add(_Bar(a.x, a.y, b.x, b.y, hwExact));
      _mark(grid, n, ox, oy, step, a, b, hwRaster);
    }
  }

  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Road) {
      poly(o.pts, o.closed, o.w / 2 + margin, o.w / 2 + margin);
    } else if (o is Line) {
      poly(o.pts, o.closed, 0, .3);
    } else if (o is Plot && o.plain) {
      poly(o.pts, true, 0, .3);
    }
  }
  if (bars.isEmpty) return FillResult.err('لا توجد شوارع أو حدود حول النقطة. ارسم الشوارع أولاً');
  final t = (n ~/ 2) * n + (n ~/ 2);
  if (grid[t] == 1) return FillResult.err('النقطة على شارع أو خط. انقر داخل البلوك');

  // تعبئة فيضية (BFS) من نقطة النقر
  final region = Uint8List(n * n);
  final q = Int32List(n * n);
  int head = 0, tail = 0;
  region[t] = 1;
  q[tail++] = t;
  while (head < tail) {
    final c = q[head++];
    final x = c % n, y = c ~/ n;
    if (x == 0 || y == 0 || x == n - 1 || y == n - 1) {
      return FillResult.err('البلوك غير مغلق أو أكبر من ${window.round()} م. أغلق الفتحات بخط أو شارع ثم أعد المحاولة');
    }
    if (region[c - 1] == 0 && grid[c - 1] == 0) {
      region[c - 1] = 1;
      q[tail++] = c - 1;
    }
    if (region[c + 1] == 0 && grid[c + 1] == 0) {
      region[c + 1] = 1;
      q[tail++] = c + 1;
    }
    if (region[c - n] == 0 && grid[c - n] == 0) {
      region[c - n] = 1;
      q[tail++] = c - n;
    }
    if (region[c + n] == 0 && grid[c + n] == 0) {
      region[c + n] = 1;
      q[tail++] = c + n;
    }
  }

  // نقاط حدود المنطقة (كلها)
  final bx = <double>[], by = <double>[];
  for (int i = 0; i < tail; i++) {
    final c = q[i];
    final x = c % n, y = c ~/ n;
    if (region[c - 1] == 0 || region[c + 1] == 0 || region[c - n] == 0 || region[c + n] == 0) {
      bx.add(ox + (x + .5) * step);
      by.add(oy + (y + .5) * step);
    }
  }
  if (bx.isEmpty) return FillResult.err('تعذّر تحديد حدود البلوك');

  // أفضل مستطيل محيط بأقل مساحة
  double extent(double deg, bool u) {
    final cs = m.cos(deg * d2r), sn = m.sin(deg * d2r);
    double lo = 1e18, hi = -1e18;
    for (int i = 0; i < bx.length; i++) {
      final val = u ? bx[i] * cs + by[i] * sn : -bx[i] * sn + by[i] * cs;
      if (val < lo) lo = val;
      if (val > hi) hi = val;
    }
    return hi - lo;
  }

  double areaAt(double deg) => extent(deg, true) * extent(deg, false);
  double best = 0, bestA = double.infinity;
  for (double a = 0; a < 90; a += 1) {
    final ar = areaAt(a);
    if (ar < bestA - 1e-9) {
      bestA = ar;
      best = a;
    }
  }
  for (double a = best - 1; a <= best + 1; a += .1) {
    final ar = areaAt(a);
    if (ar < bestA - 1e-9) {
      bestA = ar;
      best = a;
    }
  }
  final longDeg = extent(best, true) >= extent(best, false) ? best : best + 90;
  final uDeg = wAlongLong ? longDeg : longDeg + 90;
  final cs = m.cos(uDeg * d2r), sn = m.sin(uDeg * d2r);
  double umin = 1e18, umax = -1e18, vmin = 1e18, vmax = -1e18;
  for (int i = 0; i < bx.length; i++) {
    final u = bx[i] * cs + by[i] * sn, v = -bx[i] * sn + by[i] * cs;
    if (u < umin) umin = u;
    if (u > umax) umax = u;
    if (v < vmin) vmin = v;
    if (v > vmax) vmax = v;
  }
  umin -= step / 2;
  vmin -= step / 2;
  umax += step / 2;
  vmax += step / 2;

  P world(double u, double v) => P(u * cs - v * sn, u * sn + v * cs);
  bool inside(double u, double v) {
    final p = world(u, v);
    final ix = ((p.x - ox) / step).floor(), iy = ((p.y - oy) / step).floor();
    if (ix < 0 || iy < 0 || ix >= n || iy >= n) return false;
    return region[iy * n + ix] == 1;
  }

  // المستطيل الداخلي المضمون: أبعد حافة داخلية على امتداد كل الصفوف والأعمدة
  double a0 = -1e18, b0 = 1e18, c0 = -1e18, d0 = 1e18;
  const samples = 60;
  for (int k = 0; k <= samples; k++) {
    final f = .04 + .92 * k / samples;
    final v = vmin + (vmax - vmin) * f;
    double? first, last;
    for (double u = umin; u <= umax; u += .25) {
      if (inside(u, v)) {
        first ??= u;
        last = u;
      }
    }
    if (first != null && last != null) {
      if (first > a0) a0 = first;
      if (last < b0) b0 = last;
    }
    final uu = umin + (umax - umin) * f;
    double? f2, l2;
    for (double vv = vmin; vv <= vmax; vv += .25) {
      if (inside(uu, vv)) {
        f2 ??= vv;
        l2 = vv;
      }
    }
    if (f2 != null && l2 != null) {
      if (f2 > c0) c0 = f2;
      if (l2 < d0) d0 = l2;
    }
  }
  if (b0 - a0 <= 0.5 || d0 - c0 <= 0.5) return FillResult.err('شكل البلوك ضيق أو غير منتظم، تعذّر تقسيمه');

  final xl = _axisLines(cols, a0, b0, w);
  final yl = _axisLines(rows, c0, d0, l);
  final uc = (a0 + b0) / 2, vc = (c0 + d0) / 2;
  final uvx = cs, uvy = sn; // اتجاه u
  final vvx = -sn, vvy = cs; // اتجاه v
  P? cast(P o, double dx, double dy, double sign) {
    final tt = _ray(o.x, o.y, dx * sign, dy * sign, bars);
    if (tt == null) return null;
    return P(o.x + dx * sign * tt, o.y + dy * sign * tt);
  }

  final vert = List.generate(cols + 1, (_) => List<P?>.filled(rows + 1, null));
  for (int i = 1; i < cols; i++) {
    for (int j = 1; j < rows; j++) {
      vert[i][j] = world(xl[i], yl[j]);
    }
  }
  for (int j = 1; j < rows; j++) {
    final oL = cols >= 2 ? world(xl[1], yl[j]) : world(uc, yl[j]);
    final oR = cols >= 2 ? world(xl[cols - 1], yl[j]) : world(uc, yl[j]);
    vert[0][j] = cast(oL, uvx, uvy, -1);
    vert[cols][j] = cast(oR, uvx, uvy, 1);
  }
  for (int i = 1; i < cols; i++) {
    final oT = rows >= 2 ? world(xl[i], yl[1]) : world(xl[i], vc);
    final oB = rows >= 2 ? world(xl[i], yl[rows - 1]) : world(xl[i], vc);
    vert[i][0] = cast(oT, vvx, vvy, -1);
    vert[i][rows] = cast(oB, vvx, vvy, 1);
  }
  // خطوط الأضلاع الأربعة من نقطتين لكل ضلع
  final v1 = c0 + .25 * (d0 - c0), v2 = c0 + .75 * (d0 - c0);
  final u1 = a0 + .25 * (b0 - a0), u2 = a0 + .75 * (b0 - a0);
  final lp = [cast(world(uc, v1), uvx, uvy, -1), cast(world(uc, v2), uvx, uvy, -1)];
  final rp = [cast(world(uc, v1), uvx, uvy, 1), cast(world(uc, v2), uvx, uvy, 1)];
  final tp = [cast(world(u1, vc), vvx, vvy, -1), cast(world(u2, vc), vvx, vvy, -1)];
  final bp = [cast(world(u1, vc), vvx, vvy, 1), cast(world(u2, vc), vvx, vvy, 1)];
  if ([...lp, ...rp, ...tp, ...bp].any((e) => e == null)) return FillResult.err('تعذّر تحديد حدود البلوك');

  P corner(List<P?> lv, List<P?> tv, P start, P fallback) {
    final p = _lineInt(lv[0]!, lv[1]!, tv[0]!, tv[1]!);
    if (p == null) return fallback;
    final dx = p.x - start.x, dy = p.y - start.y;
    final dist = m.sqrt(dx * dx + dy * dy);
    if (dist < 1e-9) return p;
    final tt = _ray(start.x, start.y, dx / dist, dy / dist, bars);
    if (tt != null && tt < dist - 1e-6) return P(start.x + dx / dist * tt, start.y + dy / dist * tt); // قص زاوية مشطوفة
    return p;
  }

  vert[0][0] = corner(lp, tp, world(a0, c0), world(umin, vmin));
  vert[cols][0] = corner(rp, tp, world(b0, c0), world(umax, vmin));
  vert[cols][rows] = corner(rp, bp, world(b0, d0), world(umax, vmax));
  vert[0][rows] = corner(lp, bp, world(a0, d0), world(umin, vmax));

  for (final col in vert) {
    if (col.any((e) => e == null)) return FillResult.err('تعذّر تحديد حدود البلوك');
  }
  final cnt = (count == null || count <= 0 || count > rows * cols) ? rows * cols : count;
  final out = <List<P>>[];
  for (int j = 0; j < rows && out.length < cnt; j++) {
    for (int i = 0; i < cols && out.length < cnt; i++) {
      out.add([vert[i][j]!, vert[i + 1][j]!, vert[i + 1][j + 1]!, vert[i][j + 1]!]);
    }
  }
  return FillResult(out, uDeg);
}
