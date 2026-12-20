// تقسيم قطعة برسم تقريبي: ترسم شكل القطعة المطلوبة داخل الأرض بنقاطك، وتعطي المساحة
// وطول ضلع أو ضلعين، فتُكمل الخوارزمية بقية الشكل بحيث تطابق المساحة تماماً في المكان الذي رسمته،
// ثم تُحسب القطعة الجديدة + الباقي من الأرض (قد يكون الباقي قطعة أو أكثر).
//
// خطوات الإكمال:
//  1) الضلع المعلوم الأول: تحجيم الرسم كله على امتداد ذلك الضلع حول نقطة التثبيت (بداية/نهاية/وسط)،
//     فيحافظ المستطيل على كونه مستطيلاً والشبه المنحرف على شكله.
//  2) الضلع المعلوم الثاني: يُثبَّت طوله بتحريك طرفه الحر على اتجاه رسمه.
//  3) المساحة: تُزاح الرؤوس الحرة (غير المثبتة) على اتجاه واحد بمقدار s؛ المساحة دالة تربيعية في s
//     تُحل بشكل مضبوط. الرأس المرسوم على ضلع في الأرض ينزلق على ذلك الضلع فيبقى ملاصقاً للحد.
//  4) الباقي = الأرض − القطعة، بحساب الوجوه الناتجة عن تقاطع حدّيهما (لا يتطلب أن تكون الأرض محدبة).
import 'dart:math' as m;
import 'geom.dart';

class SplitDrawResult {
  /// القطعة المطلوبة بعد الإكمال.
  final List<P> piece;

  /// الباقي من الأرض (الأكبر أولاً). قد يكون فارغاً إن غطّت القطعة الأرض كلها.
  final List<List<P>> rest;
  final String? error;
  const SplitDrawResult(this.piece, this.rest) : error = null;
  const SplitDrawResult.fail(String e)
      : piece = const [],
        rest = const [],
        error = e;
}

class _Fix {
  final int i;
  final double len;
  const _Fix(this.i, this.len);
}

class _Cand {
  final List<int> idx;
  final P d;
  final bool rigid;
  const _Cand(this.idx, this.d, this.rigid);
}

/// plot: رؤوس الأرض. sketch: نقاط الرسم بالترتيب (3 فأكثر).
/// area: مساحة القطعة المطلوبة. side1/len1 و side2/len2: ضلع الرسم (من النقطة i إلى i+1) وطوله المعلوم (−1 = بدون).
/// anchor: 'start' | 'end' | 'mid' — أي نقطة من الضلع المعلوم الأول تبقى ثابتة عند تغيير طوله.
SplitDrawResult splitByDrawing(
  List<P> plot,
  List<P> sketch, {
  required double area,
  int side1 = -1,
  double len1 = 0,
  int side2 = -1,
  double len2 = 0,
  String anchor = 'start',
}) {
  final k = sketch.length;
  if (plot.length < 3) return const SplitDrawResult.fail('الأرض غير صالحة للتقسيم');
  if (k < 3) return const SplitDrawResult.fail('ارسم 3 نقاط على الأقل');
  if (!(area > 0)) return const SplitDrawResult.fail('المساحة المطلوبة يجب أن تكون أكبر من صفر');
  int s1 = side1, s2 = side2;
  double l1 = len1, l2 = len2;
  if ((s1 < 0 || s1 >= k) && s2 >= 0 && s2 < k) {
    s1 = s2;
    l1 = l2;
    s2 = -1;
  }
  final fixed = <_Fix>[];
  if (s1 >= 0 && s1 < k) {
    if (!(l1 > 0)) return const SplitDrawResult.fail('طول الضلع المعلوم الأول يجب أن يكون أكبر من صفر');
    fixed.add(_Fix(s1, l1));
  }
  if (s2 >= 0 && s2 < k && s2 != s1) {
    if (!(l2 > 0)) return const SplitDrawResult.fail('طول الضلع المعلوم الثاني يجب أن يكون أكبر من صفر');
    fixed.add(_Fix(s2, l2));
  }
  if (s2 >= 0 && s2 == s1) return const SplitDrawResult.fail('اختر ضلعين مختلفين');

  final comp = _complete(sketch, plot, area, fixed, anchor);
  if (comp.err != null) return SplitDrawResult.fail(comp.err!);
  final q = _snapBoundary(comp.v!, plot);
  final ce = _checkContained(q, plot);
  if (ce != null) return SplitDrawResult.fail(ce);
  bool touch = false;
  for (final p in q) {
    if (_distBoundary(p, plot) < 1e-6) touch = true;
  }
  if (!touch) return const SplitDrawResult.fail('يجب أن يلامس الرسم حدود الأرض (ابدأ من ضلع الأرض أو زاويتها)');

  final rest = _difference(plot, q);
  rest.sort((a, b) => polyArea(b).compareTo(polyArea(a)));
  double tot = polyArea(q);
  for (final r in rest) {
    tot += polyArea(r);
  }
  if ((tot - polyArea(plot)).abs() > 1e-3) return const SplitDrawResult.fail('تعذّر حساب الباقي من الأرض، جرّب رسماً مختلفاً');
  return SplitDrawResult(q, rest);
}

// ------------------------------------------------------------------ أدوات مساعدة

double _distBoundary(P p, List<P> poly) {
  double best = double.infinity;
  final n = poly.length;
  for (int i = 0; i < n; i++) {
    best = m.min(best, nearestOnSeg(p, poly[i], poly[(i + 1) % n]).d);
  }
  return best;
}

P _projLine(P p, P a, P b) {
  final u = (b - a).unit;
  return a + u * (p - a).dot(u);
}

/// حل A0 + b·s + c·s² = target (مع A(0)=a0, A(1)=a1, A(−1)=am) وإرجاع الجذر الأقرب للصفر.
double? _quadRoot(double a0, double a1, double am, double target) {
  final b = (a1 - am) / 2;
  final c = (a1 + am) / 2 - a0;
  if (c.abs() < 1e-10 * m.max(1.0, a0.abs())) {
    if (b.abs() < 1e-9) return null;
    return (target - a0) / b;
  }
  final disc = b * b - 4 * c * (a0 - target);
  if (disc < 0) return null;
  final r = m.sqrt(disc);
  final s1 = (-b + r) / (2 * c);
  final s2 = (-b - r) / (2 * c);
  return s1.abs() <= s2.abs() ? s1 : s2;
}

// ------------------------------------------------------------------ إكمال الشكل

Res<List<P>> _complete(List<P> sk, List<P> plot, double area, List<_Fix> fixed, String anchor) {
  final k = sk.length, n = plot.length;
  final a0 = signedArea(sk);
  if (a0.abs() < 1e-9) return const Res.fail('الرسم بلا مساحة');
  final sigma = a0 > 0 ? 1.0 : -1.0;
  final target = sigma * area;

  // موضع كل رأس من الرسم على حد الأرض: زاوية (bc) أو ضلع (be)
  final bc = List<int>.filled(k, -1);
  final be = List<int>.filled(k, -1);
  for (int j = 0; j < k; j++) {
    for (int i = 0; i < n; i++) {
      if (sk[j].distTo(plot[i]) < 1e-6) {
        bc[j] = i;
        break;
      }
    }
    if (bc[j] >= 0) continue;
    for (int i = 0; i < n; i++) {
      if (nearestOnSeg(sk[j], plot[i], plot[(i + 1) % n]).d < 1e-6) {
        be[j] = i;
        break;
      }
    }
  }

  // ---- بلا أضلاع معلومة: تكبير/تصغير متجانس يحافظ على الشكل
  if (fixed.isEmpty) {
    final f0 = m.sqrt(area / a0.abs());
    int cj = -1;
    for (int j = 0; j < k; j++) {
      if (bc[j] >= 0) {
        cj = j;
        break;
      }
    }
    if (cj >= 0) {
      final c = sk[cj];
      final List<P> out = [for (final p in sk) c + (p - c) * f0];
      return Res.ok(out);
    }
    final cen = vcenter(sk);
    List<P> scaled(double f) {
      final out = <P>[];
      for (int j = 0; j < k; j++) {
        var q = cen + (sk[j] - cen) * f;
        final e = be[j];
        if (e >= 0) q = _projLine(q, plot[e], plot[(e + 1) % n]);
        out.add(q);
      }
      return out;
    }

    bool anyEdge = false;
    for (final e in be) {
      if (e >= 0) anyEdge = true;
    }
    if (!anyEdge) return Res.ok(scaled(f0));
    double lo = 0.01, hi = 100;
    for (int it = 0; it < 200; it++) {
      final md = (lo + hi) / 2;
      if (signedArea(scaled(md)).abs() < area) {
        lo = md;
      } else {
        hi = md;
      }
    }
    return Res.ok(scaled((lo + hi) / 2));
  }

  // ---- 1) الضلع المعلوم الأول: تحجيم على امتداده حول نقطة التثبيت
  var pts = List<P>.from(sk);
  final pinned = List<bool>.filled(k, false);
  {
    final f = fixed[0];
    final a = f.i, b = (f.i + 1) % k;
    final v = sk[b] - sk[a];
    final l0 = v.len;
    if (l0 < 1e-9) return const Res.fail('الضلع المحدد بلا طول');
    final u = v * (1 / l0);
    final lam = f.len / l0;
    final P c = anchor == 'end' ? sk[b] : (anchor == 'mid' ? mid(sk[a], sk[b]) : sk[a]);
    pts = [for (final p in sk) p + u * ((p - c).dot(u) * (lam - 1))];
    pinned[a] = true;
    pinned[b] = true;
  }

  // ---- 2) الضلع المعلوم الثاني: يُضبط طوله على اتجاه رسمه
  if (fixed.length > 1) {
    final f = fixed[1];
    final a = f.i, b = (f.i + 1) % k;
    final v = pts[b] - pts[a];
    final l1 = v.len;
    if (l1 < 1e-9) return const Res.fail('الضلع الثاني بلا طول');
    final u = v * (1 / l1);
    if (pinned[a] && pinned[b]) return const Res.fail('الضلعان المحددان متطابقان');
    if (pinned[a]) {
      pts[b] = pts[a] + u * f.len;
    } else if (pinned[b]) {
      pts[a] = pts[b] - u * f.len;
    } else {
      final P c2 = anchor == 'end' ? pts[b] : (anchor == 'mid' ? mid(pts[a], pts[b]) : pts[a]);
      final lam2 = f.len / l1;
      pts[a] = c2 + (pts[a] - c2) * lam2;
      pts[b] = c2 + (pts[b] - c2) * lam2;
    }
    pinned[a] = true;
    pinned[b] = true;
  }

  // ---- إعادة التصاق الرؤوس الحرة المرسومة على حد الأرض
  for (int j = 0; j < k; j++) {
    if (pinned[j]) continue;
    if (bc[j] >= 0) {
      pts[j] = plot[bc[j]];
      pinned[j] = true;
    } else if (be[j] >= 0) {
      final e = be[j];
      pts[j] = _projLine(pts[j], plot[e], plot[(e + 1) % n]);
    }
  }
  final free = <int>[
    for (int j = 0; j < k; j++)
      if (!pinned[j]) j,
  ];

  // ---- 3) ضبط المساحة بإزاحة الرؤوس الحرة
  final cands = <_Cand>[];
  if (free.isEmpty) {
    if (k == 3 && fixed.length == 2) return _rotateTriangle(pts, fixed, area);
    if (k == 4 && fixed.length == 2 && (fixed[1].i - fixed[0].i) % 4 == 2) {
      // ضلعان متقابلان: يُزاح الضلع الثاني كاملاً (يتغير العمق)
      final j = fixed[1].i, j2 = (j + 1) % k, i0 = fixed[0].i;
      final m1 = mid(pts[i0], pts[(i0 + 1) % k]);
      final m2 = mid(pts[j], pts[j2]);
      cands.add(_Cand([j, j2], (m2 - m1).unit, true));
    } else {
      return const Res.fail('كل رؤوس الرسم مثبتة (على زوايا الأرض أو بالأطوال المحددة) فلا يمكن ضبط المساحة؛ أزل أحد الأطوال أو ابدأ الرسم بعيداً عن الزاوية');
    }
  } else if (free.length == 1) {
    final g = free[0];
    final e = be[g];
    if (e >= 0) cands.add(_Cand(free, (plot[(e + 1) % n] - plot[e]).unit, false));
    cands.add(_Cand(free, (pts[g] - pts[(g - 1 + k) % k]).unit, false));
    cands.add(_Cand(free, (pts[g] - pts[(g + 1) % k]).unit, false));
  } else {
    for (final j in free) {
      if (pinned[(j - 1 + k) % k]) cands.add(_Cand(free, (pts[j] - pts[(j - 1 + k) % k]).unit, false));
    }
    for (final j in free) {
      if (pinned[(j + 1) % k]) cands.add(_Cand(free, (pts[j] - pts[(j + 1) % k]).unit, false));
    }
    double gx = 0, gy = 0, px = 0, py = 0;
    int pc = 0;
    for (final j in free) {
      gx += pts[j].x;
      gy += pts[j].y;
    }
    for (int j = 0; j < k; j++) {
      if (pinned[j]) {
        px += pts[j].x;
        py += pts[j].y;
        pc++;
      }
    }
    if (pc > 0) {
      final cg = P(gx / free.length, gy / free.length);
      final cp = P(px / pc, py / pc);
      cands.add(_Cand(free, (cg - cp).unit, false));
    }
  }

  String? last;
  for (final c in cands) {
    if (c.d.len < 1e-9) continue;
    final dirs = <int, P>{};
    for (final j in c.idx) {
      var dj = c.d;
      final e = be[j];
      if (c.idx.length > 1 && e >= 0 && !c.rigid) {
        // رأس على حد الأرض: ينزلق على الضلع بحيث يتقدم في العمق بنفس مقدار بقية الرؤوس
        final t = (plot[(e + 1) % n] - plot[e]).unit;
        final den = t.dot(c.d);
        if (den.abs() > 0.05) dj = t * (1 / den);
      }
      dirs[j] = dj;
    }
    final base = pts;
    List<P> at(double sv) {
      final q = List<P>.from(base);
      for (final j in c.idx) {
        q[j] = base[j] + dirs[j]! * sv;
      }
      return q;
    }

    final s = _quadRoot(signedArea(at(0)), signedArea(at(1)), signedArea(at(-1)), target);
    if (s == null) {
      last = 'لا يمكن الوصول للمساحة المطلوبة بهذه الأطوال';
      continue;
    }
    final q = at(s);
    if ((signedArea(q) - target).abs() > 1e-6 * m.max(1.0, area)) {
      last = 'تعذّر ضبط المساحة';
      continue;
    }
    if (polySelfIntersects(q)) {
      last = 'الشكل الناتج يتقاطع مع نفسه، عدّل الرسم أو الأطوال';
      continue;
    }
    double minSide = double.infinity;
    for (int j = 0; j < k; j++) {
      minSide = m.min(minSide, q[j].distTo(q[(j + 1) % k]));
    }
    if (minSide < 1e-3) {
      last = 'ينتج ضلع بطول صفر، عدّل الأطوال';
      continue;
    }
    if (signedArea(q) * sigma <= 0) {
      last = 'الشكل الناتج مقلوب';
      continue;
    }
    return Res.ok(q);
  }
  return Res.fail(last ?? 'تعذّر إكمال الشكل');
}

/// مثلث بضلعين معلومين: يُدار الضلع الثاني حول الرأس المشترك حتى تتحقق المساحة.
Res<List<P>> _rotateTriangle(List<P> pts, List<_Fix> fixed, double area) {
  final f1 = fixed[0], f2 = fixed[1];
  final si = <int>{f1.i, (f1.i + 1) % 3};
  final sj = <int>{f2.i, (f2.i + 1) % 3};
  final common = si.intersection(sj);
  if (common.length != 1) return const Res.fail('الضلعان المحددان غير صالحين');
  final v = common.first;
  final p = si.firstWhere((x) => x != v);
  final q = sj.firstWhere((x) => x != v);
  final e = pts[p] - pts[v];
  final w = pts[q] - pts[v];
  final l1 = e.len, l2 = w.len;
  final x = 2 * area / (l1 * l2);
  if (x > 1 + 1e-9) return Res.fail('أكبر مساحة ممكنة بهذين الضلعين ${fmtNum(0.5 * l1 * l2)} م²');
  var th = m.asin(m.min(1.0, x));
  final th0 = m.atan2(e.cross(w).abs(), e.dot(w));
  if ((m.pi - th - th0).abs() < (th - th0).abs()) th = m.pi - th;
  final sg = e.cross(w) >= 0 ? 1.0 : -1.0;
  final ue = e.unit;
  final ang = m.atan2(ue.y, ue.x) + sg * th;
  final out = List<P>.from(pts);
  out[q] = pts[v] + P(l2 * m.cos(ang), l2 * m.sin(ang));
  if (polySelfIntersects(out)) return const Res.fail('الشكل الناتج يتقاطع مع نفسه');
  return Res.ok(out);
}

// ------------------------------------------------------------------ الاحتواء داخل الأرض

/// رؤوس القطعة القريبة (أقل من 0.1 مم) من حد الأرض تُلصق به تماماً.
List<P> _snapBoundary(List<P> q, List<P> plot) {
  const tol = 1e-4;
  final n = plot.length;
  final out = <P>[];
  for (final p in q) {
    P? best;
    for (final v in plot) {
      if (p.distTo(v) < tol) {
        best = v;
        break;
      }
    }
    if (best == null) {
      double bd = double.infinity;
      P bq = p;
      for (int i = 0; i < n; i++) {
        final h = nearestOnSeg(p, plot[i], plot[(i + 1) % n]);
        if (h.d < bd) {
          bd = h.d;
          bq = h.q;
        }
      }
      best = bd < tol ? bq : p;
    }
    out.add(best);
  }
  return out;
}

/// تقاطع حقيقي بهامش 1 ميكرومتر: الملامسة والتطابق على الحد لا يُحسبان تقاطعاً.
bool _crossStrict(P a, P b, P c, P d) {
  const eps = 1e-6;
  double sd(P o, P p, P q) {
    final l = (p - o).len;
    return l < 1e-12 ? 0.0 : (p - o).cross(q - o) / l;
  }

  final d1 = sd(a, b, c), d2 = sd(a, b, d), d3 = sd(c, d, a), d4 = sd(c, d, b);
  return ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) && ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps));
}

String? _checkContained(List<P> q, List<P> plot) {
  const tol = 1e-4;
  final k = q.length, n = plot.length;
  bool inOrOn(P p) => _distBoundary(p, plot) < tol || pointInPoly(p, plot);
  double worst = 0;
  for (final p in q) {
    if (!inOrOn(p)) worst = m.max(worst, _distBoundary(p, plot));
  }
  if (worst > 0) return 'القطعة الناتجة تخرج عن حدود الأرض بمقدار ${fmtNum(worst)} م، غيّر الطول أو مكان الرسم';
  for (int i = 0; i < k; i++) {
    final a = q[i], b = q[(i + 1) % k];
    if (!inOrOn(mid(a, b))) return 'القطعة الناتجة تخرج عن حدود الأرض (ضلع يقطع خارج الأرض)';
    for (int j = 0; j < n; j++) {
      if (_crossStrict(a, b, plot[j], plot[(j + 1) % n])) return 'القطعة الناتجة تخرج عن حدود الأرض (ضلع يقطع حدّها)';
    }
  }
  return null;
}

// ------------------------------------------------------------------ الباقي = الأرض − القطعة

List<P> _cleanPoly(List<P> p) {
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

const int _kKey = 1000000;

/// pp − qq حيث qq داخل pp (قد يلامس حدّه). يبني مخطط التقاطع ويستخرج وجوهه (faces)
/// ثم يُبقي الوجوه التي داخل pp وخارج qq.
List<List<P>> _difference(List<P> pp, List<P> qq) {
  const tol = 1e-6;
  final nodes = <P>[];
  int nid(P p) {
    for (int i = 0; i < nodes.length; i++) {
      if (nodes[i].distTo(p) < tol) return i;
    }
    nodes.add(p);
    return nodes.length - 1;
  }

  final segs = <List<int>>[];
  for (final poly in [pp, qq]) {
    final ids = <int>[for (final p in poly) nid(p)];
    for (int i = 0; i < poly.length; i++) {
      segs.add([ids[i], ids[(i + 1) % poly.length]]);
    }
  }
  // قطّع كل ضلع عند أي عقدة تقع عليه، وادمج الأضلاع المتطابقة
  final edges = <int>{};
  for (final sg in segs) {
    final a = sg[0], b = sg[1];
    if (a == b) continue;
    final on = <List<double>>[];
    for (int c = 0; c < nodes.length; c++) {
      if (c == a || c == b) continue;
      final h = nearestOnSeg(nodes[c], nodes[a], nodes[b]);
      if (h.d < tol && h.t > 1e-9 && h.t < 1 - 1e-9) on.add([h.t, c.toDouble()]);
    }
    on.sort((x, y) => x[0].compareTo(y[0]));
    final chain = <int>[a, for (final o in on) o[1].toInt(), b];
    for (int i = 0; i < chain.length - 1; i++) {
      final u = chain[i], v = chain[i + 1];
      if (u == v) continue;
      edges.add(u < v ? u * _kKey + v : v * _kKey + u);
    }
  }
  final adj = <int, List<int>>{};
  final dir = <List<int>>[];
  for (final e in edges) {
    final u = e ~/ _kKey, v = e % _kKey;
    adj.putIfAbsent(u, () => <int>[]).add(v);
    adj.putIfAbsent(v, () => <int>[]).add(u);
    dir.add([u, v]);
    dir.add([v, u]);
  }
  double ang(int u, int v) => m.atan2(nodes[v].y - nodes[u].y, nodes[v].x - nodes[u].x);
  for (final u in adj.keys) {
    adj[u]!.sort((a, b) => ang(u, a).compareTo(ang(u, b)));
  }
  // تتبّع الوجوه: الوجه على يسار كل نصف ضلع
  final visited = <int>{};
  final faces = <List<int>>[];
  for (final de in dir) {
    if (visited.contains(de[0] * _kKey + de[1])) continue;
    final face = <int>[];
    int cu = de[0], cv = de[1], guard = 0;
    while (!visited.contains(cu * _kKey + cv) && guard < 100000) {
      visited.add(cu * _kKey + cv);
      face.add(cu);
      final lst = adj[cv]!;
      final idx = lst.indexOf(cu);
      final nxt = lst[(idx - 1 + lst.length) % lst.length];
      cu = cv;
      cv = nxt;
      guard++;
    }
    faces.add(face);
  }
  final out = <List<P>>[];
  for (final f in faces) {
    final poly = <P>[for (final i in f) nodes[i]];
    if (poly.length < 3) continue;
    if (signedArea(poly) <= 1e-6) continue; // الوجه الخارجي أو منحل
    double bestLen = -1;
    int bi = 0;
    for (int i = 0; i < poly.length; i++) {
      final l = poly[i].distTo(poly[(i + 1) % poly.length]);
      if (l > bestLen) {
        bestLen = l;
        bi = i;
      }
    }
    final a = poly[bi], b = poly[(bi + 1) % poly.length];
    final d = (b - a).unit;
    final delta = m.min(1e-3, bestLen * 0.01);
    final probe = mid(a, b) + P(-d.y, d.x) * delta;
    if (pointInPoly(probe, pp) && !pointInPoly(probe, qq)) {
      final c = _cleanPoly(poly);
      if (c.length >= 3 && signedArea(c).abs() > 1e-6) out.add(c);
    }
  }
  return out;
}
