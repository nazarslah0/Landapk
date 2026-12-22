// تعديل أطوال أضلاع قطعة فعلياً (تحريك الرؤوس)، لا الأرقام المعروضة فقط.
import 'dart:math' as m;
import 'geom.dart';

bool _segX(P a, P b, P c, P d) {
  double cr(P o, P p, P q) => (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x);
  final d1 = cr(a, b, c), d2 = cr(a, b, d), d3 = cr(c, d, a), d4 = cr(c, d, b);
  return d1 * d2 < 0 && d3 * d4 < 0;
}

/// رباعي: الضلع i من v[i] إلى v[i+1]. يبقى الرأس الأول واتجاه الضلع الأول كما هما،
/// ويُحسب الباقي ليحقق الأطوال الأربعة بأقرب شكل للحالي. يعيد null إن لم يمكن تكوين الشكل.
List<P>? fitQuadSides(List<P> v, List<double> l) {
  if (v.length != 4 || l.length != 4 || l.any((e) => !(e > 0))) return null;
  final sg = signedArea(v) >= 0 ? 1.0 : -1.0;
  final u = (v[1] - v[0]).unit;
  final v0 = v[0];
  final v1 = P(v0.x + u.x * l[0], v0.y + u.y * l[0]);
  final base = m.atan2(v[2].y - v[1].y, v[2].x - v[1].x);
  for (int k = 0; k <= 628; k++) {
    for (final s in (k == 0 ? [1.0] : [1.0, -1.0])) {
      final ph = base + s * k * 0.005;
      final v2 = P(v1.x + m.cos(ph) * l[1], v1.y + m.sin(ph) * l[1]);
      final dx = v0.x - v2.x, dy = v0.y - v2.y;
      final d = m.sqrt(dx * dx + dy * dy);
      final ra = l[2], rb = l[3];
      if (d < 1e-9 || d > ra + rb || d < (ra - rb).abs()) continue;
      final a = (ra * ra - rb * rb + d * d) / (2 * d);
      final h = m.sqrt(m.max(0.0, ra * ra - a * a));
      final ex = dx / d, ey = dy / d;
      final mx = v2.x + ex * a, my = v2.y + ey * a;
      P? best;
      double bd = 1e18;
      for (final t in [1.0, -1.0]) {
        final c = P(mx - ey * h * t, my + ex * h * t);
        final q = [v0, v1, v2, c];
        if (signedArea(q) * sg <= 1e-9) continue;
        if (_segX(q[0], q[1], q[2], q[3]) || _segX(q[1], q[2], q[3], q[0])) continue;
        final dd = c.distTo(v[3]);
        if (dd < bd) {
          bd = dd;
          best = c;
        }
      }
      if (best != null) return [v0, v1, v2, best];
    }
  }
  return null;
}

/// لأي عدد أضلاع: يجعل طول الضلع i = len بتحريك رأسه الثاني على امتداد الضلع (باقي الرؤوس ثابتة).
List<P> resizeSideEnd(List<P> v, int i, double len) {
  final n = v.length;
  final a = v[i], b = v[(i + 1) % n];
  final u = (b - a).unit;
  final o = List<P>.of(v);
  o[(i + 1) % n] = P(a.x + u.x * len, a.y + u.y * len);
  return o;
}

/// لأي عدد أضلاع: رباعي → حل مباشر، غيره → ضبط تكراري حتى تتحقق **كل** الأطوال معاً.
/// يبقى الرأس الأول واتجاه الضلع الأول. يعيد null إن لم يمكن تحقيق الأطوال (لا نتيجة تقريبية).
List<P>? resizeSides(List<P> v, List<double> l) {
  final n = v.length;
  if (n < 3 || l.length != n || l.any((e) => !(e > 0))) return null;
  if (n == 4) return fitQuadSides(v, l);
  final total = l.fold<double>(0, (a, b) => a + b);
  if (l.any((e) => e >= total - e)) return null; // ضلع أطول من مجموع الباقي
  final u = (v[1] - v[0]).unit;
  final o = List<P>.of(v);
  o[1] = P(v[0].x + u.x * l[0], v[0].y + u.y * l[0]);
  for (int it = 0; it < 20000; it++) {
    var worst = 0.0;
    for (int i = 1; i < n; i++) {
      final j = (i + 1) % n;
      final a = o[i], b = o[j];
      final d = a.distTo(b);
      if (d < 1e-9) return null;
      final e = d - l[i];
      worst = m.max(worst, e.abs());
      final dx = (b.x - a.x) / d * e, dy = (b.y - a.y) / d * e;
      // الرأسان 0 و1 ثابتان
      final wa = i == 1 ? 0.0 : (j == 0 ? 1.0 : .5);
      final wb = 1.0 - wa;
      if (wa > 0) o[i] = P(a.x + dx * wa, a.y + dy * wa);
      if (wb > 0 && j != 0) o[j] = P(b.x - dx * wb, b.y - dy * wb);
    }
    if (worst < 1e-5) {
      if (signedArea(o) * signedArea(v) <= 0) return null;
      for (int i = 0; i < n; i++) {
        for (int k = i + 2; k < n; k++) {
          if (i == 0 && k == n - 1) continue;
          if (_segX(o[i], o[i + 1], o[k], o[(k + 1) % n])) return null;
        }
      }
      return o;
    }
  }
  return null;
}

/// قطعة بثلاثة أضلاع معلومة: l1 الأيسر، l2 العلوي، l3 الأيمن، والزاويتان الداخليتان عند طرفي الضلع العلوي.
/// الضلع الرابع (الواجهة) يُحسب تلقائياً بإغلاق الشكل. يعيد الرؤوس [أسفل-يسار، أعلى-يسار، أعلى-يمين، أسفل-يمين].
List<P>? threeSidePlot(double l1, double l2, double l3, double a1Deg, double a2Deg) {
  if (!(l1 > 0 && l2 > 0 && l3 > 0)) return null;
  if (!(a1Deg > 5 && a1Deg < 175 && a2Deg > 5 && a2Deg < 175)) return null;
  final a1 = a1Deg * m.pi / 180, a2 = a2Deg * m.pi / 180;
  final p1 = const P(0, 0), p2 = P(l2, 0);
  final p0 = P(l1 * m.cos(a1), l1 * m.sin(a1));
  final p3 = P(l2 - l3 * m.cos(a2), l3 * m.sin(a2));
  final q = [p0, p1, p2, p3];
  if (p0.distTo(p3) < 0.01) return null;
  if (_segX(q[0], q[1], q[2], q[3]) || _segX(q[1], q[2], q[3], q[0])) return null;
  if (polyArea(q) < 0.01) return null;
  return q;
}
