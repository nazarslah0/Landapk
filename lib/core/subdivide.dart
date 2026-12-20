// تقسيم أرض إلى قطع بمساحة مضبوطة (حتى لو كانت الأرض غير منتظمة).
// الطريقة: نظام إحداثيات (s,t) على الواجهة (s مع الواجهة، t إلى العمق)، ثم صفوف موازية للواجهة،
// وفي كل صف خطوط قطع عمودية على الواجهة. مواضع الخطوط تُحسب بالتنصيف (bisection) بحيث
// تكون مساحة كل قطعة مطابقة للهدف بدقة 1e-9، فلا تهم زوايا الأرض ولا ميل جوانبها.
import 'dart:math' as m;
import 'geom.dart';

class SubdivResult {
  final List<List<P>> plots;
  final double each; // مساحة القطعة المنتظمة
  final double leftover; // مساحة القطعة الأخيرة المنفصلة (وضع "بالضبط" فقط)
  final int rows;
  final String? error;
  const SubdivResult(this.plots, this.each, this.leftover, this.rows, [this.error]);
  const SubdivResult.fail(String e)
      : plots = const [],
        each = 0,
        leftover = 0,
        rows = 0,
        error = e;
}

List<P> _clip(List<P> poly, bool onS, double val, bool keepGe) {
  final out = <P>[];
  final n = poly.length;
  double f(P p) {
    final c = onS ? p.x : p.y;
    return keepGe ? c - val : val - c;
  }

  for (int i = 0; i < n; i++) {
    final a = poly[i], b = poly[(i + 1) % n];
    final fa = f(a), fb = f(b);
    if (fa >= 0) out.add(a);
    if ((fa >= 0) != (fb >= 0) && fa != fb) {
      final t = fa / (fa - fb);
      out.add(P(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
    }
  }
  return out;
}

List<P> _strip(List<P> poly, bool onS, double v0, double v1) => _clip(_clip(poly, onS, v0, true), onS, v1, false);

double _ar(List<P> p) => p.length < 3 ? 0 : polyArea(p);

double _bisect(double Function(double) fn, double lo, double hi, double target) {
  for (int i = 0; i < 100; i++) {
    final mid = (lo + hi) / 2;
    if (fn(mid) < target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}

List<P> _clean(List<P> p) {
  final o = <P>[];
  for (final q in p) {
    if (o.isEmpty || o.last.distTo(q) > 1e-7) o.add(q);
  }
  while (o.length > 1 && o.first.distTo(o.last) <= 1e-7) {
    o.removeLast();
  }
  bool changed = true;
  while (changed && o.length > 3) {
    changed = false;
    for (int i = 0; i < o.length; i++) {
      final a = o[(i + o.length - 1) % o.length], b = o[i], c = o[(i + 1) % o.length];
      final cr = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cr.abs() <= 1e-9 * m.max(1.0, a.distTo(b) * b.distTo(c))) {
        o.removeAt(i);
        changed = true;
        break;
      }
    }
  }
  return o;
}

/// poly: رؤوس الأرض. front: رقم الضلع الذي يمثل الواجهة (من poly[front] إلى poly[front+1]).
/// area: المساحة المطلوبة للقطعة. width: عرض القطعة على الواجهة (0 = تلقائي). depth: العمق (0 = تلقائي).
/// equal=true: عدد القطع = round(المساحة الكلية ÷ area) وتتساوى كلها تماماً.
/// equal=false: كل قطعة area بالضبط والباقي قطعة منفصلة.
SubdivResult subdivideLand(List<P> poly, {required int front, required double area, double width = 0, double depth = 0, bool equal = true}) {
  final n = poly.length;
  if (n < 3 || front < 0 || front >= n) return const SubdivResult.fail('الأرض غير صالحة للتقسيم');
  if (!(area > 0)) return const SubdivResult.fail('المساحة المطلوبة يجب أن تكون أكبر من صفر');
  final pf = poly[front], pg = poly[(front + 1) % n];
  final fl = pf.distTo(pg);
  if (fl < 1e-9) return const SubdivResult.fail('الواجهة المختارة بلا طول');
  final u = P((pg.x - pf.x) / fl, (pg.y - pf.y) / fl);
  var v = P(-u.y, u.x);
  final ctr = vcenter(poly);
  if ((ctr.x - pf.x) * v.x + (ctr.y - pf.y) * v.y < 0) v = P(-v.x, -v.y);
  final loc = [
    for (final p in poly) P((p.x - pf.x) * u.x + (p.y - pf.y) * u.y, (p.x - pf.x) * v.x + (p.y - pf.y) * v.y),
  ];
  final tot = _ar(loc);
  if (tot < area * .5) return const SubdivResult.fail('مساحة الأرض أصغر من نصف القطعة المطلوبة');
  double tmin = 1e18, tmax = -1e18;
  for (final p in loc) {
    tmin = m.min(tmin, p.y);
    tmax = m.max(tmax, p.y);
  }
  final dd = tmax - tmin;
  if (dd < 1e-9) return const SubdivResult.fail('الأرض بلا عمق');

  int cntAll;
  double ap, left = 0;
  if (equal) {
    cntAll = m.max(1, (tot / area).round());
    ap = tot / cntAll;
  } else {
    cntAll = m.max(1, (tot / area + 1e-9).floor());
    ap = area;
    left = tot - cntAll * area;
  }
  final meanChord = tot / dd;
  int rows;
  if (depth > 0) {
    rows = m.max(1, (dd / depth).round());
  } else if (width > 0) {
    final perRow = m.max(1, (meanChord / width).round());
    rows = m.max(1, (cntAll / perRow).round());
  } else {
    rows = 1;
  }
  rows = m.min(rows, cntAll);

  final pieces = <List<P>>[];
  double t0 = tmin;
  int remN = cntAll;
  for (int k = 0; k < rows; k++) {
    final left0 = rows - k;
    int cnt = (remN / left0).round();
    cnt = m.max(1, m.min(cnt, remN - (left0 - 1)));
    final last = k == rows - 1;
    double t1;
    if (last && equal) {
      t1 = tmax;
    } else {
      final t0c = t0;
      t1 = _bisect((t) => _ar(_strip(loc, false, t0c, t)), t0, tmax, cnt * ap);
    }
    final row = _strip(loc, false, t0, t1);
    if (_ar(row) < 1e-9) break;
    double s0 = 1e18, s1 = -1e18;
    for (final p in row) {
      s0 = m.min(s0, p.x);
      s1 = m.max(s1, p.x);
    }
    double sp = s0 - 1;
    for (int i = 0; i < cnt; i++) {
      if (i == cnt - 1) {
        pieces.add(_strip(row, true, sp, s1 + 1));
      } else {
        final spc = sp;
        final sc = _bisect((s) => _ar(_strip(row, true, spc, s)), sp, s1, ap);
        pieces.add(_strip(row, true, sp, sc));
        sp = sc;
      }
    }
    t0 = t1;
    remN -= cnt;
  }
  double leftArea = 0;
  if (!equal && left > 1e-6 && t0 < tmax) {
    final rest = _strip(loc, false, t0, tmax + 1);
    leftArea = _ar(rest);
    if (leftArea > 1e-6) pieces.add(rest);
  }
  final world = <List<P>>[];
  for (final pc in pieces) {
    final c = _clean(pc);
    if (c.length < 3 || _ar(c) < 1e-6) continue;
    world.add([for (final q in c) P(pf.x + u.x * q.x + v.x * q.y, pf.y + u.y * q.x + v.y * q.y)]);
  }
  if (world.isEmpty) return const SubdivResult.fail('تعذّر التقسيم، جرّب واجهة أخرى');
  return SubdivResult(world, ap, leftArea, rows);
}
