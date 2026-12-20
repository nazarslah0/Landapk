// الالتقاط: رؤوس، منتصفات، حواف، شبكة، تعامد.
import 'dart:math' as m;
import 'geom.dart';
import 'model.dart';
import 'project.dart';

class SnapRes {
  final P p;
  final String kind; // end | mid | edge | grid | none | ortho | sw
  const SnapRes(this.p, this.kind);
}

class SnapOpts {
  bool grid = true;
  bool objects = true;
  bool ortho = false;
  double step = .5;
  SnapOpts({this.grid = true, this.objects = true, this.ortho = false, this.step = .5});
}

SnapRes snapPoint(Project pr, P raw, double tol, SnapOpts o, {P? from, Set<int> skip = const {}}) {
  var p = raw;
  if (o.ortho && from != null) {
    final d = p - from;
    p = d.x.abs() >= d.y.abs() ? P(p.x, from.y) : P(from.x, p.y);
  }
  if (o.objects) {
    SnapRes? best;
    double bd = tol;
    void tryP(P q, String k) {
      final d = q.distTo(raw);
      if (d < bd) {
        bd = d;
        best = SnapRes(q, k);
      }
    }

    for (final ob in pr.objs) {
      if (skip.contains(ob.id) || !pr.live(ob) || ob is ImageObj || ob is TextObj || ob is Compass || ob is Tree) continue;
      for (final v in ob.verts) {
        tryP(v, 'end');
      }
      for (final s in ob.segs) {
        tryP(mid(s[0], s[1]), 'mid');
      }
    }
    for (final b in pr.blocks) {
      final h = pr.blockHull(b);
      if (h.length < 3) continue;
      final oh = offsetConvex(h, b.w);
      for (int i = 0; i < oh.length; i++) {
        tryP(oh[i], 'sw');
      }
    }
    if (best != null) return best!;
    bd = tol;
    for (final ob in pr.objs) {
      if (skip.contains(ob.id) || !pr.live(ob) || ob is ImageObj) continue;
      for (final s in ob.segs) {
        final h = nearestOnSeg(raw, s[0], s[1]);
        if (h.d < bd) {
          bd = h.d;
          best = SnapRes(h.q, 'edge');
        }
      }
    }
    if (best != null) return best!;
  }
  if (o.grid && o.step > 0) {
    return SnapRes(P((p.x / o.step).roundToDouble() * o.step, (p.y / o.step).roundToDouble() * o.step), 'grid');
  }
  return SnapRes(p, o.ortho ? 'ortho' : 'none');
}

/// أقرب كائن قابل للتحديد تحت النقطة (يفضّل الأصغر/الأعلى).
Obj? pickAt(Project pr, P p, double tol) {
  Obj? best;
  double bs = double.infinity;
  for (final o in pr.objs.reversed) {
    if (!pr.selectable(o)) continue;
    if (!o.hit(p, tol)) continue;
    final b = o.bounds;
    final s = m.max(b.w * b.h, 1e-6);
    // خطوط ونصوص وأبعاد لها أولوية على المساحات
    final pri = (o is Plot) ? s : s * .001;
    if (pri < bs) {
      bs = pri;
      best = o;
    }
  }
  return best;
}

List<int> pickInBox(Project pr, Box bx, {bool crossing = false}) {
  final out = <int>[];
  for (final o in pr.objs) {
    if (!pr.selectable(o)) continue;
    final b = o.bounds;
    if (crossing ? bx.hits(b) : bx.containsBox(b)) out.add(o.id);
  }
  return out;
}
