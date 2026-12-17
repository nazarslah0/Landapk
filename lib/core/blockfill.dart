// تعبئة بلوك بنقرة: يكتشف المنطقة المغلقة حول نقطة النقر (بين الشوارع والخطوط وحدود الأراضي المضلعة)
// ثم يملؤها بقطع مستطيلة بالأبعاد المطلوبة، بأفضل اتجاه يطابق شكل البلوك.
import 'dart:math' as m;
import 'dart:typed_data';
import 'geom.dart';
import 'model.dart';
import 'project.dart';

class FillResult {
  final List<List<P>> plots;
  final double angleDeg; // اتجاه محور العرض
  final String? error;
  FillResult(this.plots, this.angleDeg) : error = null;
  FillResult.err(String e)
      : plots = const [],
        angleDeg = 0,
        error = e;
}

void _mark(Uint8List g, int n, double ox, double oy, double step, P a, P b, double hw) {
  final minx = m.min(a.x, b.x) - hw, maxx = m.max(a.x, b.x) + hw;
  final miny = m.min(a.y, b.y) - hw, maxy = m.max(a.y, b.y) + hw;
  final ix0 = ((minx - ox) / step).floor().clamp(0, n - 1).toInt(), ix1 = ((maxx - ox) / step).ceil().clamp(0, n - 1).toInt();
  final iy0 = ((miny - oy) / step).floor().clamp(0, n - 1).toInt(), iy1 = ((maxy - oy) / step).ceil().clamp(0, n - 1).toInt();
  if (maxx < ox || minx > ox + n * step || maxy < oy || miny > oy + n * step) return;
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

FillResult fillBlock(Project pr, P tap,
    {required double w, required double l, double margin = 0, bool wAlongLong = true, double window = 400, double step = .25, int maxPlots = 3000}) {
  if (w <= 0 || l <= 0) return FillResult.err('الطول والعرض يجب أن يكونا أكبر من صفر');
  final n = (window / step).round();
  final ox = tap.x - window / 2, oy = tap.y - window / 2;
  final grid = Uint8List(n * n);
  void poly(List<P> pts, bool closed, double hw) {
    if (pts.length < 2) return;
    final cnt = closed ? pts.length : pts.length - 1;
    for (int i = 0; i < cnt; i++) {
      _mark(grid, n, ox, oy, step, pts[i], pts[(i + 1) % pts.length], hw);
    }
  }

  int barriers = 0;
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Road) {
      poly(o.pts, o.closed, o.w / 2 + margin);
      barriers++;
    } else if (o is Line) {
      poly(o.pts, o.closed, .3);
      barriers++;
    } else if (o is Plot && o.plain) {
      poly(o.pts, true, .3);
      barriers++;
    }
  }
  if (barriers == 0) return FillResult.err('لا توجد شوارع أو حدود حول النقطة. ارسم الشوارع أولاً');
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

  // نقاط حدود المنطقة
  final bx = <double>[], by = <double>[];
  final stride = tail > 40000 ? tail ~/ 6000 : 1;
  for (int i = 0; i < tail; i += 1) {
    final c = q[i];
    final x = c % n, y = c ~/ n;
    final edge = region[c - 1] == 0 || region[c + 1] == 0 || region[c - n] == 0 || region[c + n] == 0;
    if (edge && (i % stride == 0)) {
      bx.add(ox + (x + .5) * step);
      by.add(oy + (y + .5) * step);
    }
  }
  if (bx.isEmpty) return FillResult.err('تعذّر تحديد حدود البلوك');

  // أفضل مستطيل محيط بأقل مساحة
  double areaAt(double deg) {
    final cs = m.cos(deg * d2r), sn = m.sin(deg * d2r);
    double u0 = 1e18, u1 = -1e18, v0 = 1e18, v1 = -1e18;
    for (int i = 0; i < bx.length; i++) {
      final u = bx[i] * cs + by[i] * sn, v = -bx[i] * sn + by[i] * cs;
      if (u < u0) u0 = u;
      if (u > u1) u1 = u;
      if (v < v0) v0 = v;
      if (v > v1) v1 = v;
    }
    return (u1 - u0) * (v1 - v0);
  }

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
  // المحور الأطول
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

  final longDeg = extent(best, true) >= extent(best, false) ? best : best + 90;
  final uDeg = wAlongLong ? longDeg : longDeg + 90;
  final cs = m.cos(uDeg * d2r), sn = m.sin(uDeg * d2r);
  double u0 = 1e18, u1 = -1e18, v0 = 1e18, v1 = -1e18;
  for (int i = 0; i < bx.length; i++) {
    final u = bx[i] * cs + by[i] * sn, v = -bx[i] * sn + by[i] * cs;
    if (u < u0) u0 = u;
    if (u > u1) u1 = u;
    if (v < v0) v0 = v;
    if (v > v1) v1 = v;
  }
  u0 -= step / 2;
  v0 -= step / 2;
  u1 += step / 2;
  v1 += step / 2;
  final cols = ((u1 - u0 + .15) / w).floor(), rows = ((v1 - v0 + .15) / l).floor();
  if (cols <= 0 || rows <= 0) return FillResult(const [], uDeg);
  if (cols * rows > maxPlots) return FillResult.err('عدد القطع كبير جداً (${cols * rows}). تحقق من الأبعاد');

  bool inside(double u, double v) {
    final x = u * cs - v * sn, y = u * sn + v * cs;
    final ix = ((x - ox) / step).floor(), iy = ((y - oy) / step).floor();
    if (ix < 0 || iy < 0 || ix >= n || iy >= n) return false;
    return region[iy * n + ix] == 1;
  }

  P world(double u, double v) => P(u * cs - v * sn, u * sn + v * cs);
  const ins = .35;
  final out = <List<P>>[];
  for (int j = 0; j < rows; j++) {
    for (int i = 0; i < cols; i++) {
      final a = u0 + i * w, b = a + w, c = v0 + j * l, d = c + l;
      final ok = inside(a + ins, c + ins) &&
          inside(b - ins, c + ins) &&
          inside(b - ins, d - ins) &&
          inside(a + ins, d - ins) &&
          inside((a + b) / 2, (c + d) / 2) &&
          inside((a + b) / 2, c + ins) &&
          inside((a + b) / 2, d - ins) &&
          inside(a + ins, (c + d) / 2) &&
          inside(b - ins, (c + d) / 2);
      if (ok) out.add([world(a, c), world(b, c), world(b, d), world(a, d)]);
    }
  }
  return FillResult(out, uDeg);
}
