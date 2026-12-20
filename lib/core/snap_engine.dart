// محرك المغناطيس المستقل (بلا اعتماد على Flutter).
// الأنواع: رأس-رأس، رأس-ضلع، ضلع-ضلع، نهايات، تقاطع، عمودي، امتداد، منتصف، شبكة، محاذاة.
// نطاق الالتقاط بالبكسل (ثابت تقريباً على الشاشة) ويُحوَّل إلى وحدات المتر حسب التكبير.
import 'dart:math' as m;
import 'geom.dart';
import 'model.dart';
import 'project.dart';
import 'spatial.dart';

enum SnapKind { vertex, edge, edgeEdge, mid, intersection, perpendicular, extension, align, grid, none }

class SnapSettings {
  bool enabled = true;
  double radiusPx = 14; // قوة الالتقاط
  bool vertex = true, edge = true, edgeEdge = true, mid = true, intersection = true, perpendicular = true, extension = true, align = true;
  bool grid = true;
  double gridStep = .5;
  bool roads = true; // الالتقاط مع الشوارع والأرصفة
  bool vertexFirst = true; // أولوية الرؤوس على الأضلاع
  bool ortho = false;

  Map<String, dynamic> toJson() => {
        'en': enabled, 'r': radiusPx, 'v': vertex, 'e': edge, 'ee': edgeEdge, 'm': mid, 'i': intersection,
        'p': perpendicular, 'x': extension, 'a': align, 'g': grid, 'gs': gridStep, 'ro': roads, 'vf': vertexFirst, 'or': ortho,
      };
  void loadJson(Map<String, dynamic> j) {
    enabled = j['en'] != false;
    radiusPx = ((j['r'] ?? 14) as num).toDouble();
    vertex = j['v'] != false;
    edge = j['e'] != false;
    edgeEdge = j['ee'] != false;
    mid = j['m'] != false;
    intersection = j['i'] != false;
    perpendicular = j['p'] != false;
    extension = j['x'] != false;
    align = j['a'] != false;
    grid = j['g'] != false;
    gridStep = ((j['gs'] ?? .5) as num).toDouble();
    roads = j['ro'] != false;
    vertexFirst = j['vf'] != false;
    ortho = j['or'] == true;
  }
}

class SnapResult {
  final P t; // إزاحة إضافية تُضاف للحركة الخام
  final SnapKind kind;
  final P? mark; // موضع العلامة المرئية
  final String key; // مفتاح الهدف للاستقرار (hysteresis)
  const SnapResult(this.t, this.kind, this.mark, this.key);
  static const none = SnapResult(P.zero, SnapKind.none, null, '');
}

class _Pt {
  final P p;
  final int owner;
  final bool road;
  const _Pt(this.p, this.owner, this.road);
}

class _Sg {
  final P a, b;
  final int owner;
  final bool road;
  const _Sg(this.a, this.b, this.owner, this.road);
  Box get box => Box(m.min(a.x, b.x), m.min(a.y, b.y), m.max(a.x, b.x), m.max(a.y, b.y));
}

/// ميزات جسم متحرك: نقاط وقطع مستقيمة.
class Features {
  final List<P> pts = [];
  final List<List<P>> segs = [];
  bool get isEmpty => pts.isEmpty;
}

class _Cand {
  final P t;
  final SnapKind kind;
  final P mark;
  final double score; // أصغر = أفضل
  final String key;
  _Cand(this.t, this.kind, this.mark, this.score, this.key);
}

class SnapEngine {
  final SnapSettings s;
  final SpatialIndex<_Pt> _pi;
  final SpatialIndex<_Sg> _si;
  final double tol; // بوحدة المتر (= radiusPx / k)
  final double k;
  final Set<int> excluded;

  SnapEngine._(this.s, this._pi, this._si, this.tol, this.k, this.excluded);

  /// يبني الأهداف الثابتة من كل العناصر غير المستبعدة (المتحركة).
  factory SnapEngine.build(Project pr, SnapSettings s, double k, Set<int> excluded) {
    final tol = s.radiusPx / k;
    final cell = cellFor(tol);
    final pi = SpatialIndex<_Pt>(cell), si = SpatialIndex<_Sg>(cell);
    void addPt(P p, int o, bool road) => pi.insert(_Pt(p, o, road), Box(p.x, p.y, p.x, p.y));
    void addSeg(P a, P b, int o, bool road) {
      if (a.distTo(b) < 1e-9) return;
      final sg = _Sg(a, b, o, road);
      si.insert(sg, sg.box);
    }

    // كتل الأرصفة الثابتة
    final movingBlock = <Block>{};
    for (final b in pr.blocks) {
      if (b.ids.any(excluded.contains)) movingBlock.add(b);
    }
    for (final o in pr.objs) {
      if (excluded.contains(o.id) || !pr.live(o) || o is ImageObj || o is TextObj || o is Compass || o is Tree || o is Dim) continue;
      if (o is Road) {
        for (final p in o.pts) {
          addPt(p, o.id, true);
        }
        for (final e in o.edges) {
          addSeg(e.a, e.b, o.id, true);
        }
        for (final sg in o.segs) {
          addSeg(sg[0], sg[1], o.id, true);
        }
        continue;
      }
      for (final p in o.verts) {
        addPt(p, o.id, false);
      }
      for (final sg in o.segs) {
        addSeg(sg[0], sg[1], o.id, false);
      }
    }
    for (final b in pr.blocks) {
      if (movingBlock.contains(b)) continue;
      for (final e in pr.sidewalkEdges(b)) {
        addPt(e.a, -1, true);
        addSeg(e.a, e.b, -1, true);
      }
    }
    return SnapEngine._(s, pi, si, tol, k, excluded);
  }

  /// ميزات مجموعة كائنات متحركة (رؤوس + أضلاع + حواف الشوارع + حدود الأرصفة).
  static Features featuresOf(Project pr, Set<int> ids) {
    final f = Features();
    for (final o in pr.objsOf(ids)) {
      if (o is ImageObj || o is TextObj || o is Compass || o is Tree) continue;
      f.pts.addAll(o.verts);
      for (final sg in o.segs) {
        f.segs.add(sg);
      }
      if (o is Road) {
        for (final e in o.edges) {
          f.segs.add([e.a, e.b]);
        }
      }
    }
    for (final b in pr.blocks) {
      if (b.ids.isNotEmpty && b.ids.every(ids.contains)) {
        for (final e in pr.sidewalkEdges(b)) {
          f.pts.add(e.a);
          f.segs.add([e.a, e.b]);
        }
      }
    }
    return f;
  }

  bool _allowed(bool road) => !road || s.roads;

  // ------------------------------------------------------------------ تحريك مجموعة
  /// [feat] ميزات الجسم بعد تطبيق الحركة الخام. [last] آخر التقاط (للاستقرار).
  SnapResult snapMove(Features feat, {SnapResult? last, P? gridRef}) {
    if (!s.enabled || feat.isEmpty) {
      return _gridOnly(feat, gridRef);
    }
    final c = _collect(feat);
    // استقرار: إن بقي الهدف السابق ضمن 1.35×النطاق فالزمه
    if (last != null && last.kind != SnapKind.none && last.key.isNotEmpty) {
      for (final x in c) {
        if (x.key == last.key && x.t.len <= tol * 1.35) return SnapResult(x.t, x.kind, x.mark, x.key);
      }
    }
    if (c.isEmpty) return _gridOnly(feat, gridRef);
    c.sort((a, b) => a.score.compareTo(b.score));
    var best = c.first;
    var t = best.t;
    var mark = best.mark;
    var kind = best.kind;
    // تمريرة ثانية: بعد ضلع-ضلع أو ضلع، حاذِ رأساً مع رأس على الامتداد
    if (best.kind == SnapKind.edgeEdge || best.kind == SnapKind.edge || best.kind == SnapKind.align) {
      final moved = Features();
      for (final p in feat.pts) {
        moved.pts.add(p + t);
      }
      P? t2;
      double d2 = tol;
      P? mk;
      for (final p in moved.pts) {
        for (final q in _pi.near(p, tol)) {
          if (!_allowed(q.road)) continue;
          final d = q.p.distTo(p);
          if (d < d2) {
            d2 = d;
            t2 = q.p - p;
            mk = q.p;
          }
        }
      }
      if (t2 != null && mk != null && s.vertex) {
        t = t + t2;
        mark = mk;
        kind = SnapKind.vertex;
      }
    }
    return SnapResult(t, kind, mark, best.key);
  }

  SnapResult _gridOnly(Features feat, P? ref) {
    if (!s.grid || s.gridStep <= 0 || ref == null) return SnapResult.none;
    final st = s.gridStep;
    final g = P((ref.x / st).roundToDouble() * st, (ref.y / st).roundToDouble() * st);
    final d = g - ref;
    if (d.len > tol) return SnapResult.none;
    return SnapResult(d, SnapKind.grid, g, 'grid');
  }

  List<_Cand> _collect(Features f) {
    final out = <_Cand>[];
    final px = k; // بكسل لكل متر
    double pen(SnapKind kd) {
      final vf = s.vertexFirst ? 1.0 : 0.0;
      switch (kd) {
        case SnapKind.vertex:
          return 0;
        case SnapKind.edgeEdge:
          return 3 + 4 * vf;
        case SnapKind.mid:
          return 4;
        case SnapKind.edge:
          return 6 + 10 * vf;
        case SnapKind.align:
          return 14;
        default:
          return 18;
      }
    }

    // نقاط متحركة -> نقاط ثابتة / أضلاع ثابتة
    for (final p in f.pts) {
      if (s.vertex) {
        for (final q in _pi.near(p, tol)) {
          if (!_allowed(q.road)) continue;
          final d = q.p.distTo(p);
          if (d <= tol) out.add(_Cand(q.p - p, SnapKind.vertex, q.p, d * px + pen(SnapKind.vertex), 'v${q.owner}:${rd(q.p.x)},${rd(q.p.y)}'));
        }
      }
      if (s.edge || s.mid) {
        for (final sg in _si.near(p, tol)) {
          if (!_allowed(sg.road)) continue;
          final h = nearestOnSeg(p, sg.a, sg.b);
          if (s.mid) {
            final mp = mid(sg.a, sg.b);
            final dm = mp.distTo(p);
            if (dm <= tol) out.add(_Cand(mp - p, SnapKind.mid, mp, dm * px + pen(SnapKind.mid), 'm${sg.owner}:${rd(mp.x)},${rd(mp.y)}'));
          }
          if (s.edge && h.d <= tol) {
            out.add(_Cand(h.q - p, SnapKind.edge, h.q, h.d * px + pen(SnapKind.edge), 'e${sg.owner}:${rd(sg.a.x)},${rd(sg.a.y)}'));
          }
        }
      }
      if (s.align) {
        // محاذاة عمودية/أفقية مع رؤوس ثابتة قريبة (ضمن نافذة بحث محدودة)
        for (final q in _pi.query(Box(p.x - tol, p.y - tol * 40, p.x + tol, p.y + tol * 40))) {
          if (!_allowed(q.road)) continue;
          final dx = (q.p.x - p.x).abs();
          if (dx <= tol && dx > 1e-9) out.add(_Cand(P(q.p.x - p.x, 0), SnapKind.align, q.p, dx * px + pen(SnapKind.align), 'ax${q.owner}:${rd(q.p.x)}'));
        }
        for (final q in _pi.query(Box(p.x - tol * 40, p.y - tol, p.x + tol * 40, p.y + tol))) {
          if (!_allowed(q.road)) continue;
          final dy = (q.p.y - p.y).abs();
          if (dy <= tol && dy > 1e-9) out.add(_Cand(P(0, q.p.y - p.y), SnapKind.align, q.p, dy * px + pen(SnapKind.align), 'ay${q.owner}:${rd(q.p.y)}'));
        }
      }
    }
    // أضلاع متحركة: رأس ثابت -> ضلع متحرك، وضلع-ضلع متوازٍ
    if (s.vertex || s.edge || s.edgeEdge) {
      for (final sg in f.segs) {
        final a = sg[0], b = sg[1];
        final len = a.distTo(b);
        if (len < 1e-9) continue;
        final u = (b - a).unit;
        final bx = Box(m.min(a.x, b.x) - tol, m.min(a.y, b.y) - tol, m.max(a.x, b.x) + tol, m.max(a.y, b.y) + tol);
        if (s.edge || s.vertex) {
          for (final q in _pi.query(bx)) {
            if (!_allowed(q.road)) continue;
            final h = nearestOnSeg(q.p, a, b);
            if (h.d <= tol) out.add(_Cand(q.p - h.q, SnapKind.edge, q.p, h.d * px + pen(SnapKind.edge) - 2, 'r${q.owner}:${rd(q.p.x)},${rd(q.p.y)}'));
          }
        }
        if (s.edgeEdge) {
          for (final t in _si.query(bx)) {
            if (!_allowed(t.road)) continue;
            final v = t.b - t.a, tl = v.len;
            if (tl < 1e-9) continue;
            final tu = v * (1 / tl);
            // توازي (أي اتجاه)
            if (u.cross(tu).abs() > 0.0349) continue; // ~2°
            final n = tu.perp;
            final d = (a - t.a).dot(n);
            if (d.abs() > tol) continue;
            // تداخل طولي كافٍ
            final pa = (a - t.a).dot(tu), pb = (b - t.a).dot(tu);
            final ov = m.min(m.max(pa, pb), tl) - m.max(m.min(pa, pb), 0);
            if (ov < m.min(.3, m.min(len, tl) * .5)) continue;
            final tr = n * (-d);
            final mk = mid(a, b) + tr;
            out.add(_Cand(tr, SnapKind.edgeEdge, mk, d.abs() * px + pen(SnapKind.edgeEdge), 'ee${t.owner}:${rd(t.a.x)},${rd(t.a.y)}'));
          }
        }
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ نقطة مفردة (أدوات الرسم)
  /// يلتقط نقطة خام. [from] آخر نقطة مرسومة (للعمودي والامتداد والتعامد).
  SnapResult snapPointAt(P raw, {P? from}) {
    var p = raw;
    if (s.ortho && from != null) {
      final d = p - from;
      p = d.x.abs() >= d.y.abs() ? P(p.x, from.y) : P(from.x, p.y);
    }
    if (!s.enabled) return SnapResult(p - raw, SnapKind.none, null, '');
    final c = <_Cand>[];
    final px = k;
    void add(P q, SnapKind kd, double base, String key) {
      final d = q.distTo(raw);
      if (d <= tol) c.add(_Cand(q - raw, kd, q, d * px + base, key));
    }

    final segs = _si.near(raw, tol * 2).where((e) => _allowed(e.road)).toList();
    if (s.vertex) {
      for (final q in _pi.near(raw, tol)) {
        if (_allowed(q.road)) add(q.p, SnapKind.vertex, 0, 'v${q.owner}:${rd(q.p.x)},${rd(q.p.y)}');
      }
    }
    if (s.intersection) {
      for (int i = 0; i < segs.length && i < 40; i++) {
        for (int j = i + 1; j < segs.length && j < 40; j++) {
          final x = segIntersect(segs[i].a, segs[i].b, segs[j].a, segs[j].b);
          if (x != null) add(x, SnapKind.intersection, 1, 'i${rd(x.x)},${rd(x.y)}');
        }
      }
    }
    for (final sg in segs) {
      if (s.mid) add(mid(sg.a, sg.b), SnapKind.mid, 3, 'm${sg.owner}:${rd(sg.a.x)},${rd(sg.a.y)}');
      if (s.edge) {
        final h = nearestOnSeg(raw, sg.a, sg.b);
        add(h.q, SnapKind.edge, 8, 'e${sg.owner}:${rd(sg.a.x)},${rd(sg.a.y)}');
      }
      if (s.perpendicular && from != null) {
        final u = (sg.b - sg.a).unit;
        final f = sg.a + u * (from - sg.a).dot(u);
        final t = (f - sg.a).dot(u);
        if (t >= 0 && t <= sg.a.distTo(sg.b)) add(f, SnapKind.perpendicular, 5, 'p${sg.owner}:${rd(sg.a.x)},${rd(sg.a.y)}');
      }
      if (s.extension) {
        final u = (sg.b - sg.a).unit;
        final t = (raw - sg.a).dot(u), l = sg.a.distTo(sg.b);
        if (t < 0 || t > l) {
          final q = sg.a + u * t;
          add(q, SnapKind.extension, 9, 'x${sg.owner}:${rd(sg.a.x)},${rd(sg.a.y)}');
        }
      }
    }
    if (s.align) {
      for (final q in _pi.near(raw, tol * 30)) {
        if (!_allowed(q.road)) continue;
        if ((q.p.x - raw.x).abs() <= tol) add(P(q.p.x, raw.y), SnapKind.align, 12, 'ax${q.owner}:${rd(q.p.x)}');
        if ((q.p.y - raw.y).abs() <= tol) add(P(raw.x, q.p.y), SnapKind.align, 12, 'ay${q.owner}:${rd(q.p.y)}');
      }
    }
    if (c.isEmpty) {
      if (s.grid && s.gridStep > 0) {
        final st = s.gridStep;
        final g = P((p.x / st).roundToDouble() * st, (p.y / st).roundToDouble() * st);
        return SnapResult(g - raw, SnapKind.grid, g, 'grid');
      }
      return SnapResult(p - raw, p == raw ? SnapKind.none : SnapKind.align, null, '');
    }
    c.sort((a, b) => a.score.compareTo(b.score));
    final b = c.first;
    return SnapResult(b.t, b.kind, b.mark, b.key);
  }
}

// ---------------------------------------------------------------------- التحقق من التداخل
/// هل تتداخل قطعتان بمساحة (وليس مجرد تماس)؟
bool plotsOverlap(List<P> a, List<P> b, {double eps = 1e-6}) {
  final ba = boundsOf(a), bb = boundsOf(b);
  if (ba.x1 - eps <= bb.x0 || bb.x1 - eps <= ba.x0 || ba.y1 - eps <= bb.y0 || bb.y1 - eps <= ba.y0) {
    return false;
  }
  for (int i = 0; i < a.length; i++) {
    for (int j = 0; j < b.length; j++) {
      if (segProperCross(a[i], a[(i + 1) % a.length], b[j], b[(j + 1) % b.length])) return true;
    }
  }
  // احتواء: مركز ثقل أحدهما داخل الآخر
  bool inside(List<P> x, List<P> y) {
    final c = areaCentroid(x);
    return pointInPoly(c, y) && !_onBoundary(c, y, eps * 10);
  }

  return inside(a, b) || inside(b, a) || _samePoly(a, b, eps);
}

bool _onBoundary(P p, List<P> y, double e) {
  for (int i = 0; i < y.length; i++) {
    if (nearestOnSeg(p, y[i], y[(i + 1) % y.length]).d <= e) return true;
  }
  return false;
}

bool _samePoly(List<P> a, List<P> b, double eps) {
  if (a.length != b.length) return false;
  for (final p in a) {
    if (!b.any((q) => q.distTo(p) < eps * 10)) return false;
  }
  return true;
}

/// أكبر فجوة صغيرة بين حدود قطعتين متجاورتين (للاختبار): أصغر مسافة بين الرؤوس والأضلاع.
double plotsGap(List<P> a, List<P> b) {
  double best = double.infinity;
  for (final p in a) {
    for (int j = 0; j < b.length; j++) {
      best = m.min(best, nearestOnSeg(p, b[j], b[(j + 1) % b.length]).d);
    }
  }
  for (final p in b) {
    for (int j = 0; j < a.length; j++) {
      best = m.min(best, nearestOnSeg(p, a[j], a[(j + 1) % a.length]).d);
    }
  }
  return best;
}
