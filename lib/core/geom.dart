// النواة الهندسية: دوال نقية بلا اعتماد على Flutter. الإحداثيات بالمتر، ومحور Y لأسفل.
import 'dart:math' as m;

const double kEps = 1e-9;
const double d2r = m.pi / 180;
const double r2d = 180 / m.pi;

class P {
  final double x;
  final double y;
  const P(this.x, this.y);
  static const P zero = P(0, 0);
  P operator +(P o) => P(x + o.x, y + o.y);
  P operator -(P o) => P(x - o.x, y - o.y);
  P operator *(double k) => P(x * k, y * k);
  P operator -() => P(-x, -y);
  double get len => m.sqrt(x * x + y * y);
  double dot(P o) => x * o.x + y * o.y;
  double cross(P o) => x * o.y - y * o.x;
  P get unit {
    final l = len;
    return l < 1e-12 ? P.zero : P(x / l, y / l);
  }

  /// عمود على اليمين (في نظام y لأسفل).
  P get perp => P(y, -x);

  /// تدوير بدرجات؛ الموجب = باتجاه عقارب الساعة على الشاشة.
  P rotated(double deg, [P c = P.zero]) {
    final a = deg * d2r, cs = m.cos(a), sn = m.sin(a);
    final dx = x - c.x, dy = y - c.y;
    return P(c.x + dx * cs - dy * sn, c.y + dx * sn + dy * cs);
  }

  double distTo(P o) => (this - o).len;
  bool nearTo(P o, [double eps = 1e-7]) => (x - o.x).abs() < eps && (y - o.y).abs() < eps;
  List<double> toJson() => [_r(x), _r(y)];
  factory P.fromJson(dynamic j) => P((j[0] as num).toDouble(), (j[1] as num).toDouble());
  @override
  String toString() => 'P($x, $y)';
}

double _r(double v) => (v * 1e5).roundToDouble() / 1e5;
double rd(double v) => _r(v);
double mod360(double a) {
  final r = a % 360;
  return r < 0 ? r + 360 : r;
}

P lerp(P a, P b, double t) => P(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
P mid(P a, P b) => lerp(a, b, .5);

class Box {
  final double x0, y0, x1, y1;
  const Box(this.x0, this.y0, this.x1, this.y1);
  double get w => x1 - x0;
  double get h => y1 - y0;
  P get center => P((x0 + x1) / 2, (y0 + y1) / 2);
  bool hits(Box o) => !(o.x1 < x0 || o.x0 > x1 || o.y1 < y0 || o.y0 > y1);
  bool containsBox(Box o) => o.x0 >= x0 && o.x1 <= x1 && o.y0 >= y0 && o.y1 <= y1;
  Box inflate(double d) => Box(x0 - d, y0 - d, x1 + d, y1 + d);
  Box union(Box o) => Box(m.min(x0, o.x0), m.min(y0, o.y0), m.max(x1, o.x1), m.max(y1, o.y1));
}

Box boundsOf(Iterable<P> pts) {
  double x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
  for (final p in pts) {
    if (p.x < x0) x0 = p.x;
    if (p.y < y0) y0 = p.y;
    if (p.x > x1) x1 = p.x;
    if (p.y > y1) y1 = p.y;
  }
  return Box(x0, y0, x1, y1);
}

double signedArea(List<P> c) {
  double s = 0;
  for (int i = 0; i < c.length; i++) {
    final a = c[i], b = c[(i + 1) % c.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s / 2;
}

double polyArea(List<P> c) => signedArea(c).abs();

double perimeter(List<P> c, {bool closed = true}) {
  double s = 0;
  final n = closed ? c.length : c.length - 1;
  for (int i = 0; i < n; i++) {
    s += c[i].distTo(c[(i + 1) % c.length]);
  }
  return s;
}

/// متوسط الرؤوس (مركز الشكل المستخدم لوضع النصوص).
P vcenter(List<P> c) {
  double x = 0, y = 0;
  for (final p in c) {
    x += p.x;
    y += p.y;
  }
  return P(x / c.length, y / c.length);
}

/// المركز الهندسي الحقيقي للمضلع.
P areaCentroid(List<P> c) {
  final a = signedArea(c);
  if (a.abs() < 1e-12) return vcenter(c);
  double cx = 0, cy = 0;
  for (int i = 0; i < c.length; i++) {
    final p = c[i], q = c[(i + 1) % c.length];
    final f = p.x * q.y - q.x * p.y;
    cx += (p.x + q.x) * f;
    cy += (p.y + q.y) * f;
  }
  return P(cx / (6 * a), cy / (6 * a));
}

bool pointInPoly(P p, List<P> c) {
  bool r = false;
  for (int i = 0, j = c.length - 1; i < c.length; j = i++) {
    final a = c[i], b = c[j];
    if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) r = !r;
  }
  return r;
}

class SegHit {
  final P q;
  final double t;
  final double d;
  const SegHit(this.q, this.t, this.d);
}

SegHit nearestOnSeg(P p, P a, P b) {
  final dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy;
  double t = l > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / l : 0;
  t = t.clamp(0.0, 1.0);
  final q = P(a.x + t * dx, a.y + t * dy);
  return SegHit(q, t, p.distTo(q));
}

/// تقاطع قطعتين مستقيمتين؛ null إن لم يتقاطعا.
P? segIntersect(P a, P b, P c, P d) {
  final r = b - a, s = d - c, den = r.cross(s);
  if (den.abs() < 1e-12) return null;
  final t = (c - a).cross(s) / den, u = (c - a).cross(r) / den;
  if (t < -1e-9 || t > 1 + 1e-9 || u < -1e-9 || u > 1 + 1e-9) return null;
  return P(a.x + t * r.x, a.y + t * r.y);
}

/// تقاطع قطعتين تقاطعاً حقيقياً (داخلياً) فقط.
bool segProperCross(P a, P b, P c, P d) {
  double cr(P o, P p, P q) => (p - o).cross(q - o);
  return cr(a, b, c) * cr(a, b, d) < -1e-12 && cr(c, d, a) * cr(c, d, b) < -1e-12;
}

bool polySelfIntersects(List<P> p) {
  final n = p.length;
  for (int i = 0; i < n; i++) {
    for (int j = i + 1; j < n; j++) {
      if (j == i + 1 || (i == 0 && j == n - 1)) continue;
      if (segProperCross(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n])) return true;
    }
  }
  return false;
}

List<P> convexHull(List<P> pts) {
  final p = [...pts]..sort((a, b) => a.x != b.x ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
  if (p.length < 3) return p;
  double cr(P o, P a, P b) => (a - o).cross(b - o);
  final lo = <P>[], up = <P>[];
  for (final q in p) {
    while (lo.length > 1 && cr(lo[lo.length - 2], lo[lo.length - 1], q) <= 0) lo.removeLast();
    lo.add(q);
  }
  for (final q in p.reversed) {
    while (up.length > 1 && cr(up[up.length - 2], up[up.length - 1], q) <= 0) up.removeLast();
    up.add(q);
  }
  lo.removeLast();
  up.removeLast();
  return [...lo, ...up];
}

/// إزاحة مضلع محدّب للخارج بمسافة d (زوايا حادة mitre).
List<P> offsetConvex(List<P> h, double d) {
  final n = h.length;
  if (n < 3) return List<P>.from(h);
  final c = vcenter(h);
  final nr = <P>[];
  for (int i = 0; i < n; i++) {
    final a = h[i], b = h[(i + 1) % n];
    var u = (b - a).unit.perp;
    if (u.dot(a - c) < 0) u = -u;
    nr.add(u);
  }
  final out = <P>[];
  for (int i = 0; i < n; i++) {
    final p = nr[(i - 1 + n) % n], q = nr[i];
    final k = d / (1 + p.dot(q));
    out.add(P(h[i].x + (p.x + q.x) * k, h[i].y + (p.y + q.y) * k));
  }
  return out;
}

/// نتيجة عملية قد تفشل برسالة.
class Res<T> {
  final T? v;
  final String? err;
  const Res.ok(T this.v) : err = null;
  const Res.fail(String this.err) : v = null;
  bool get ok => err == null;
}

double interiorAngle(List<P> p, int i) {
  final n = p.length;
  final v = p[i], a = (p[(i + n - 1) % n] - v).unit, b = (p[(i + 1) % n] - v).unit;
  return m.acos(a.dot(b).clamp(-1.0, 1.0)) * r2d;
}

/// تدوير الزوايا بقوس. idx==null → كل الزوايا.
Res<List<P>> filletPoly(List<P> pts, double r, {List<int>? idx}) {
  final n = pts.length;
  if (!(r > 0)) return const Res.fail('أدخل نصف قطر أكبر من صفر');
  final want = idx ?? List<int>.generate(n, (i) => i);
  final t = List<double>.filled(n, 0);
  final arcs = <int, List<P>>{};
  for (final i in want) {
    final v = pts[i], up = (pts[(i + n - 1) % n] - v).unit, un = (pts[(i + 1) % n] - v).unit;
    final al = m.acos(up.dot(un).clamp(-1.0, 1.0));
    if (al > 3.1 || al < .02) {
      if (idx != null) return const Res.fail('الزاوية مستقيمة تقريباً — لا حاجة لتدويرها');
      continue;
    }
    final tt = r / m.tan(al / 2);
    final bs = up + un, bl = bs.len;
    final h = r / m.sin(al / 2);
    final c = P(v.x + bs.x / bl * h, v.y + bs.y / bl * h);
    final a = v + up * tt, b = v + un * tt;
    t[i] = tt;
    final a0 = m.atan2(a.y - c.y, a.x - c.x);
    final a1 = m.atan2(b.y - c.y, b.x - c.x);
    var d = a1 - a0;
    while (d > m.pi) d -= 2 * m.pi;
    while (d < -m.pi) d += 2 * m.pi;
    final st = m.max(3, (d.abs() / (m.pi / 18)).ceil());
    final arc = <P>[];
    for (int j = 0; j <= st; j++) {
      final q = a0 + d * j / st;
      arc.add(P(c.x + m.cos(q) * r, c.y + m.sin(q) * r));
    }
    arcs[i] = arc;
  }
  for (int i = 0; i < n; i++) {
    final j = (i + 1) % n, l = pts[i].distTo(pts[j]);
    if (t[i] + t[j] > l - 1e-6) return Res.fail('نصف القطر كبير: لا يتسع على ضلع طوله ${l.toStringAsFixed(2)} م');
  }
  final out = <P>[];
  for (int i = 0; i < n; i++) {
    final a = arcs[i];
    if (a == null) {
      out.add(pts[i]);
    } else {
      out.addAll(a);
    }
  }
  if (polySelfIntersects(out)) return const Res.fail('النتيجة تُسبب تقاطع أضلاع الشكل مع نفسه');
  return Res.ok(out);
}

Res<List<P>> chamferPoly(List<P> pts, int i, double d) {
  final n = pts.length, v = pts[i];
  final lp = v.distTo(pts[(i + n - 1) % n]), ln = v.distTo(pts[(i + 1) % n]);
  if (!(d > 0)) return const Res.fail('أدخل مسافة أكبر من صفر');
  if (d >= lp - 1e-6 || d >= ln - 1e-6) return Res.fail('المسافة أكبر من أو تساوي طول أحد الضلعين (${m.min(lp, ln).toStringAsFixed(2)} م)');
  final a = v + (pts[(i + n - 1) % n] - v).unit * d, b = v + (pts[(i + 1) % n] - v).unit * d;
  final out = [...pts.sublist(0, i), a, b, ...pts.sublist(i + 1)];
  if (polySelfIntersects(out)) return const Res.fail('النتيجة تُسبب تقاطع الأضلاع');
  return Res.ok(out);
}

/// ضبط زاوية عند الرأس i إلى theta درجة.
/// mode: 'vertex' يحرّك الرأس فقط على قوس الوتر؛ 'next'/'prev' يدوّر الضلع المجاور.
Res<List<P>> setCornerAngle(List<P> pts, int i, double theta, String mode) {
  if (!(theta > 1 && theta < 179)) return const Res.fail('الزاوية يجب أن تكون بين 1° و179°');
  final n = pts.length, ip = (i + n - 1) % n, inx = (i + 1) % n;
  final v = pts[i], pp = pts[ip], nn = pts[inx];
  final out = List<P>.from(pts);
  final t = theta * d2r;
  if (mode == 'vertex') {
    final mpt = mid(pp, nn), dd = pp.distTo(nn);
    if (dd < 1e-6) return const Res.fail('الرأسان المجاوران متطابقان');
    var nx = (nn - pp).perp.unit;
    if ((v - mpt).dot(nx) < 0) nx = -nx;
    final rr = dd / (2 * m.sin(t));
    final c = mpt + nx * (rr * m.cos(t));
    var u = (v - c).unit;
    if (v.distTo(c) < 1e-9) u = nx;
    var w = c + u * rr;
    if ((w - mpt).dot(nx) <= 1e-9) w = c + nx * rr;
    out[i] = w;
  } else {
    final up = (pp - v).unit, un = (nn - v).unit;
    final s = up.cross(un) >= 0 ? 1.0 : -1.0;
    if (mode == 'next') {
      out[inx] = v + up.rotated(s * theta) * v.distTo(nn);
    } else {
      out[ip] = v + un.rotated(-s * theta) * v.distTo(pp);
    }
  }
  for (int k = 0; k < out.length; k++) {
    if (out[k].distTo(out[(k + 1) % out.length]) < 1e-4) return const Res.fail('ينتج عن ذلك ضلع بطول صفر');
  }
  if (polySelfIntersects(out)) return const Res.fail('النتيجة تُسبب تقاطع أضلاع القطعة مع نفسها');
  return Res.ok(out);
}

String fmtNum(double v, [int dec = 2]) {
  var s = v.toStringAsFixed(dec);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  if (s == '-0') s = '0';
  return s;
}
