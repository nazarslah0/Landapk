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
