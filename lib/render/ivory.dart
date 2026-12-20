// النمط العاجي: هندسة مشتركة بين رسم Canvas (PNG/PDF) وSVG. لا تعتمد على Canvas.
import 'dart:math' as m;
import 'dart:ui' show Color;
import '../core/geom.dart';
import '../core/model.dart';
import '../core/project.dart';
import 'palette.dart';

/// واجهة رسم مجرّدة وحداتها مم على الورقة (نقطة الأصل أعلى يسار الورقة).
abstract class Gx {
  void rrect(double x, double y, double w, double h, double r, {Color? fill, Color? stroke, double sw = .2});
  void circle(double cx, double cy, double r, {Color? fill, Color? stroke, double sw = .2});
  void poly(List<P> pts, {Color? fill, Color? stroke, double sw = .2, bool close = true});
  void line(double x0, double y0, double x1, double y1, Color col, double sw, {double? dash});
  void text(String s, double cx, double cy, double size, Color col, {bool bold = false, double rotDeg = 0});
  double textW(String s, double size, {bool bold = false});
  void tree(double cx, double cy, double r);
}

/// تقدير عرض النص (للـSVG ولتحديد فجوة اسم الشارع).
double estTextW(String s, double size, {bool bold = false}) => s.runes.length * size * (bold ? .6 : .55);

// ───────────────────────── هندسة مساعدة ─────────────────────────

/// يدوّر زوايا مضلع بقوس تربيعي (نصف قطر r) ويعيد نقاطه.
List<P> roundPoly(List<P> poly, double r, {int steps = 6}) {
  final n = poly.length;
  if (n < 3 || r <= 0) return List<P>.from(poly);
  final out = <P>[];
  for (int i = 0; i < n; i++) {
    final prev = poly[(i + n - 1) % n], cur = poly[i], next = poly[(i + 1) % n];
    final d1 = cur.distTo(prev), d2 = cur.distTo(next);
    if (d1 < 1e-9 || d2 < 1e-9) {
      out.add(cur);
      continue;
    }
    final d = m.min(r, m.min(d1, d2) * .5);
    final a = P(cur.x + (prev.x - cur.x) * d / d1, cur.y + (prev.y - cur.y) * d / d1);
    final b = P(cur.x + (next.x - cur.x) * d / d2, cur.y + (next.y - cur.y) * d / d2);
    for (int s = 0; s <= steps; s++) {
      final t = s / steps, u = 1 - t;
      out.add(P(u * u * a.x + 2 * u * t * cur.x + t * t * b.x, u * u * a.y + 2 * u * t * cur.y + t * t * b.y));
    }
  }
  return out;
}

/// أين يوضع اسم الشارع: منتصف أطول مقطع، مع المسافة التراكمية s على طول المسار.
class RoadLabelSpot {
  final P pos;
  final P dir;
  final double s; // مسافة تراكمية على المسار
  RoadLabelSpot(this.pos, this.dir, this.s);
}

RoadLabelSpot? roadLabelSpot(Road r, double textWorld) {
  final n = r.closed ? r.pts.length : r.pts.length - 1;
  if (n < 1) return null;
  double cum = 0, best = 0, bestS = 0;
  int bi = -1;
  for (int i = 0; i < n; i++) {
    final l = r.pts[i].distTo(r.pts[(i + 1) % r.pts.length]);
    if (l > best) {
      best = l;
      bi = i;
      bestS = cum + l / 2;
    }
    cum += l;
  }
  if (bi < 0 || textWorld > best * .9) return null;
  final a = r.pts[bi], b = r.pts[(bi + 1) % r.pts.length];
  return RoadLabelSpot(mid(a, b), b - a, bestS);
}

/// خط متقطّع متصل عبر الزوايا. gapC>=0 يترك فجوة نصف عرضها gapHalf حول المسافة gapC (لاسم الشارع).
List<List<P>> dashPolylines(List<P> pts, bool closed, double on, double off, {double gapC = -1, double gapHalf = 0}) {
  final out = <List<P>>[];
  final cnt = pts.length;
  final n = closed ? cnt : cnt - 1;
  if (n < 1 || on <= 0) return out;
  final cum = <double>[0];
  for (int i = 0; i < n; i++) {
    cum.add(cum.last + pts[i].distTo(pts[(i + 1) % cnt]));
  }
  final total = cum.last;
  if (total <= 0) return out;
  P at(double s) {
    int i = 0;
    while (i < n - 1 && cum[i + 1] < s) {
      i++;
    }
    final a = pts[i], b = pts[(i + 1) % cnt];
    final l = cum[i + 1] - cum[i];
    final t = l <= 0 ? 0.0 : ((s - cum[i]) / l).clamp(0.0, 1.0);
    return P(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
  }

  void add(double s0, double s1) {
    if (s1 - s0 < on * .2) return;
    final l = <P>[at(s0)];
    for (int i = 1; i < n; i++) {
      if (cum[i] > s0 + 1e-9 && cum[i] < s1 - 1e-9) l.add(pts[i]);
    }
    l.add(at(s1));
    out.add(l);
  }

  final period = on + off;
  final g0 = gapC - gapHalf, g1 = gapC + gapHalf;
  for (double s = 0; s < total; s += period) {
    final e = m.min(s + on, total);
    if (gapC >= 0 && e > g0 && s < g1) {
      if (g0 > s) add(s, g0);
      if (e > g1) add(g1, e);
    } else {
      add(s, e);
    }
  }
  return out;
}

/// خطوط مونة الطابوق (صفوف متداخلة) داخل صندوق. bw×bh بالمتر.
List<List<P>> brickLines(Box b, double bw, double bh) {
  final out = <List<P>>[];
  if (bw <= 0 || bh <= 0) return out;
  final r0 = (b.y0 / bh).floor(), r1 = (b.y1 / bh).ceil();
  if ((r1 - r0) * ((b.x1 - b.x0) / bw + 2) > 400000) return out; // حماية
  for (int r = r0; r <= r1; r++) {
    final y = r * bh;
    out.add([P(b.x0, y), P(b.x1, y)]);
    final off = r.isOdd ? bw / 2 : 0.0;
    final c0 = ((b.x0 - off) / bw).floor(), c1 = ((b.x1 - off) / bw).ceil();
    for (int c = c0; c <= c1; c++) {
      final x = c * bw + off;
      out.add([P(x, y), P(x, y + bh)]);
    }
  }
  return out;
}

class TreeSpot {
  final P c;
  final double r;
  const TreeSpot(this.c, this.r);
}

/// أشجار تلقائية على الأرصفة (على طول الحافة الخارجية)، لا تقع داخل القطع ولا تتزاحم.
List<TreeSpot> autoTrees(Project pr, {double maxR = 2.0}) {
  final out = <TreeSpot>[];
  if (!pr.autoTrees) return out;
  final plots = pr.plots.where(pr.live).toList();
  final gap = pr.treeGap <= 1 ? 30.0 : pr.treeGap;
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    final oh = offsetConvex(h, b.w);
    final r = m.min(b.w * .55, maxR);
    if (r < .25) continue;
    final cen = vcenter(oh);
    final n = oh.length;
    for (int i = 0; i < n; i++) {
      final a = oh[i], q = oh[(i + 1) % n];
      final l = a.distTo(q);
      if (l < r * 2.5) continue;
      final u = P((q.x - a.x) / l, (q.y - a.y) / l);
      var nv = u.perp;
      if (nv.dot(P(cen.x - a.x, cen.y - a.y)) < 0) nv = -nv;
      final cnt = m.max(1, (l / gap).round());
      for (int j = 0; j < cnt; j++) {
        final t = (j + .5) / cnt * l;
        final p = P(a.x + u.x * t + nv.x * b.w * .5, a.y + u.y * t + nv.y * b.w * .5);
        if (plots.any((pl) => pointInPoly(p, pl.pts))) continue;
        if (out.any((o) => o.c.distTo(p) < r * 1.6)) continue;
        out.add(TreeSpot(p, r));
        if (out.length >= 5000) return out;
      }
    }
  }
  return out;
}

/// صندوق محتوى المشروع (بلا الصور المرجعية)، يشمل الأرصفة.
Box? contentBox(Project pr) {
  Box? bx;
  void add(Box b) => bx = bx == null ? b : bx!.union(b);
  for (final o in pr.objs) {
    if (!pr.live(o) || o is ImageObj) continue;
    add(o.bounds);
  }
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    add(boundsOf(offsetConvex(h, b.w)));
  }
  return bx;
}

const List<double> kNiceScales = [100, 200, 250, 300, 400, 500, 600, 750, 800, 1000, 1250, 1500, 2000, 2500, 3000, 4000, 5000, 7500, 10000];

class FitResult {
  final double scale, ox, oy;
  const FitResult(this.scale, this.ox, this.oy);
}

/// يختار أقرب مقياس مناسب ويوسّط المحتوى في المساحة المتاحة من الورقة (تاركاً panelMm على اليمين).
FitResult fitPage(Box content, double wMm, double hMm, {double marginMm = 16, double panelMm = 0}) {
  final aw = m.max(20.0, wMm - 2 * marginMm - panelMm), ah = m.max(20.0, hMm - 2 * marginMm);
  final cw = m.max(content.w, 1.0), ch = m.max(content.h, 1.0);
  final need = m.max(cw * 1000 / aw, ch * 1000 / ah);
  double sc = kNiceScales.last;
  for (final s in kNiceScales) {
    if (s >= need) {
      sc = s;
      break;
    }
  }
  if (need > kNiceScales.last) sc = (need / 500).ceil() * 500.0;
  final ctr = content.center;
  final mmw = sc / 1000;
  return FitResult(sc, ctr.x - (marginMm + aw / 2) * mmw, ctr.y - (marginMm + ah / 2) * mmw);
}

// ───────────────────────── الإطار واللوحة الجانبية ─────────────────────────

const double kPanelMm = 62;

void _compass(Gx g, Pal pal, double cx, double cy, double R) {
  final navy = pal.paperLine, blue = pal.dim;
  g.circle(cx, cy, R, stroke: navy, sw: .35);
  g.circle(cx, cy, R * .86, stroke: navy, sw: .15);
  P dir(double deg) => P(m.sin(deg * d2r), -m.cos(deg * d2r)); // 0 = شمال (أعلى)
  void spike(double deg, double len, double wid, Color c1, Color c2) {
    final tip = P(cx + dir(deg).x * len, cy + dir(deg).y * len);
    final l = P(cx + dir(deg - 45).x * wid, cy + dir(deg - 45).y * wid);
    final r = P(cx + dir(deg + 45).x * wid, cy + dir(deg + 45).y * wid);
    g.poly([tip, P(cx, cy), l], fill: c1, stroke: navy, sw: .12);
    g.poly([tip, P(cx, cy), r], fill: c2, stroke: navy, sw: .12);
  }

  final lightC = Color.lerp(blue, const Color(0xFFFFFFFF), .75)!;
  for (final d in const [45.0, 135.0, 225.0, 315.0]) {
    spike(d, R * .62, R * .13, lightC, blue.withValues(alpha: .55));
  }
  for (final d in const [0.0, 90.0, 180.0, 270.0]) {
    spike(d, R * .98, R * .22, navy, blue);
  }
  g.circle(cx, cy, R * .07, fill: const Color(0xFFFFFFFF), stroke: navy, sw: .15);
  final ls = R * .21;
  g.text('شمال', cx, cy - R - ls * .9, ls, navy, bold: true);
  g.text('جنوب', cx, cy + R + ls * .9, ls, navy, bold: true);
  g.text('شرق', cx + R + g.textW('شرق', ls, bold: true) / 2 + ls * .35, cy, ls, navy, bold: true);
  g.text('غرب', cx - R - g.textW('غرب', ls, bold: true) / 2 - ls * .35, cy, ls, navy, bold: true);
}

void _cartouche(Gx g, Project pr, Pal pal, double x, double y, double w, double h) {
  final navy = pal.paperLine;
  g.rrect(x, y, w, h, 1.5, fill: pal.plotF, stroke: navy, sw: .45);
  g.rrect(x + 1.1, y + 1.1, w - 2.2, h - 2.2, 1, stroke: pal.gold, sw: .2);
  var size = h * .3;
  final nm = pr.name.isEmpty ? 'مخطط الأراضي' : pr.name;
  final tw = g.textW(nm, size, bold: true);
  final maxW = w - 6;
  if (tw > maxW) size *= maxW / tw;
  g.text(nm, x + w / 2, y + h * .38, m.max(size, 1.6), navy, bold: true);
  final ly = y + h * .62;
  g.line(x + w * .2, ly, x + w * .8, ly, pal.gold, .25);
  g.poly([P(x + w / 2, ly - .9), P(x + w / 2 + .9, ly), P(x + w / 2, ly + .9), P(x + w / 2 - .9, ly)], fill: pal.gold);
  g.text('مقياس 1 : ${pr.page.scale.round()}', x + w / 2, y + h * .8, m.min(2.6, h * .16), pal.text);
}

void _scaleBar(Gx g, Project pr, Pal pal, double cx, double y, double maxMm) {
  final navy = pal.paperLine;
  final mmPerM = 1000 / pr.page.scale;
  double L = 5;
  for (final c in const [5.0, 10.0, 20.0, 25.0, 50.0, 100.0, 200.0, 500.0]) {
    if (c * mmPerM <= maxMm) L = c;
  }
  final len = L * mmPerM, x0 = cx - len / 2;
  for (int i = 0; i < 4; i++) {
    g.rrect(x0 + len * i / 4, y, len / 4, 1.6, 0, fill: i.isEven ? navy : const Color(0xFFFFFFFF), stroke: navy, sw: .15);
  }
  g.text('0', x0, y + 4, 2.2, pal.text);
  g.text('${L.round()} م', x0 + len, y + 4, 2.2, pal.text);
}

/// الإطار المزدوج واللوحة الجانبية (الاسم، البوصلة، مفتاح الخريطة، مقياس الرسم). وحدات مم.
void ivoryDecor(Gx g, Project pr, Pal pal, double W, double H) {
  final pg = pr.page;
  final navy = pal.paperLine;
  g.rrect(5, 5, W - 10, H - 10, 3, stroke: navy, sw: .9);
  g.rrect(7.2, 7.2, W - 14.4, H - 14.4, 2, stroke: navy, sw: .3);
  final bar = pg.bar;
  if (!pg.legend) {
    if (pg.north) _compass(g, pal, W - 7.2 - 22, 7.2 + 26, 12);
    if (pg.titleBlock) _cartouche(g, pr, pal, W - 7.2 - 3 - 80, H - 7.2 - 3 - 18, 80, 18);
    if (bar) _scaleBar(g, pr, pal, 7.2 + 36, H - 7.2 - 10, 60);
    return;
  }
  final px = W - 7.2 - 3 - kPanelMm, py = 7.2 + 3, pw = kPanelMm, ph = H - 14.4 - 6;
  g.rrect(px, py, pw, ph, 2, fill: pal.paper, stroke: navy, sw: .5);
  _cartouche(g, pr, pal, px + 3, py + 3, pw - 6, 24);
  double cur = py + 33;
  if (pg.north) {
    _compass(g, pal, px + pw / 2, cur + 22, 16);
    cur += 48;
  }
  // مفتاح الخريطة
  final reserve = bar ? 14.0 : 3.0;
  final rowH = m.min(9.0, (py + ph - cur - 7 - reserve - 2) / 5);
  if (rowH >= 4.5) {
    final lx = px + 3, lw = pw - 6;
    g.rrect(lx, cur, lw, 7 + rowH * 5, 1.5, fill: const Color(0xFFFFFFFF), stroke: navy, sw: .35);
    g.rrect(lx, cur, lw, 7, 1.5, fill: navy);
    g.text('مفتاح الخريطة', lx + lw / 2, cur + 3.6, 3.3, const Color(0xFFFFFFFF), bold: true);
    final sx = lx + lw - 3 - 13; // يمين الصف: العينة
    final names = const ['قطعة أرض', 'شارع', 'رصيف', 'بردورة', 'شجرة'];
    for (int i = 0; i < 5; i++) {
      final cy = cur + 7 + rowH * (i + .5);
      final sh = m.min(5.0, rowH * .6);
      switch (i) {
        case 0:
          g.rrect(sx, cy - sh / 2, 13, sh, .4, fill: pal.plotF, stroke: pal.plotB, sw: .25);
        case 1:
          g.rrect(sx, cy - sh / 2, 13, sh, .4, fill: pal.stF);
          g.line(sx + 1, cy, sx + 12, cy, pal.roadLine, .35, dash: 1.8);
        case 2:
          g.rrect(sx, cy - sh / 2, 13, sh, .4, fill: pal.swF);
          for (double yy = cy - sh / 2 + 1.1; yy < cy + sh / 2 - .3; yy += 1.1) {
            g.line(sx, yy, sx + 13, yy, const Color(0x80FFFFFF), .13);
          }
          for (double xx = sx + 1.8; xx < sx + 13; xx += 1.8) {
            g.line(xx, cy - sh / 2, xx, cy + sh / 2, const Color(0x80FFFFFF), .13);
          }
        case 3:
          g.line(sx, cy, sx + 13, cy, const Color(0xFFFFFFFF), 1.3);
          g.line(sx, cy, sx + 13, cy, pal.curb, 1.3, dash: 1.4);
        case 4:
          g.tree(sx + 6.5, cy, m.min(2.6, rowH * .36));
      }
      final tw = g.textW(names[i], 3.0);
      g.text(names[i], sx - 2.5 - tw / 2, cy, 3.0, pal.text);
    }
    cur += 7 + rowH * 5 + 4;
  }
  if (bar) _scaleBar(g, pr, pal, px + pw / 2, m.min(cur + 2, py + ph - 9), pw - 14);
}

// ───────────────────────── تقوّس الشوارع مع زوايا القطع ─────────────────────────

/// زاوية مقوّسة في بلوك (قوس مكتشف من رؤوس غلافه): المركز ونصف القطر وعرض الرصيف.
class CornerArc {
  final P c;
  final double r;
  final double sw;
  const CornerArc(this.c, this.r, this.sw);
}

P? _circumCenter(P a, P b, P c) {
  final d = 2 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y));
  if (d.abs() < 1e-9) return null;
  final a2 = a.x * a.x + a.y * a.y, b2 = b.x * b.x + b.y * b.y, c2 = c.x * c.x + c.y * c.y;
  return P((a2 * (b.y - c.y) + b2 * (c.y - a.y) + c2 * (a.y - b.y)) / d, (a2 * (c.x - b.x) + b2 * (a.x - c.x) + c2 * (b.x - a.x)) / d);
}

/// يكتشف أقواس زوايا القطع في كل بلوك: سلسلة ≥3 رؤوس متتالية، كل انعطاف فيها صغير (≤50°) ومجموعها ≥40°.
/// الزاوية القائمة العادية (رأس واحد) لا تُعد قوساً فتبقى الشوارع عندها 90°.
List<CornerArc> blockArcs(Project pr) {
  final out = <CornerArc>[];
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    final n = h.length;
    if (n < 5) continue;
    final turn = List<double>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      final a = h[(i + n - 1) % n], c = h[i], d = h[(i + 1) % n];
      final u = c - a, v = d - c;
      turn[i] = m.atan2(u.cross(v), u.dot(v)).abs() * r2d;
    }
    final soft = [for (int i = 0; i < n; i++) turn[i] <= 50 && turn[i] > .5];
    if (soft.every((e) => e)) continue;
    int start = 0;
    while (soft[start]) {
      start++;
    }
    int i = 1;
    while (i <= n) {
      final idx = (start + i) % n;
      if (!soft[idx]) {
        i++;
        continue;
      }
      final run = <int>[];
      while (i <= n && soft[(start + i) % n]) {
        run.add((start + i) % n);
        i++;
      }
      if (run.length < 3) continue;
      final tot = run.fold(0.0, (s, k) => s + turn[k]);
      if (tot < 40) continue;
      final c = _circumCenter(h[run.first], h[run[run.length ~/ 2]], h[run.last]);
      if (c == null) continue;
      final r = c.distTo(h[run[run.length ~/ 2]]);
      if (r < .3) continue;
      out.add(CornerArc(c, r, b.w));
    }
  }
  return out;
}

/// يقوّس رؤوس خط مسار بنصف قطر rOf(i) (0 = بلا تقويس).
List<P> roundVertices(List<P> pts, bool closed, double Function(int) rOf, {int steps = 8}) {
  final n = pts.length;
  final out = <P>[];
  for (int i = 0; i < n; i++) {
    final end = !closed && (i == 0 || i == n - 1);
    final r = end ? 0.0 : rOf(i);
    if (r <= 0) {
      out.add(pts[i]);
      continue;
    }
    final v = pts[i], a = pts[(i + n - 1) % n], b = pts[(i + 1) % n];
    final d1 = v.distTo(a), d2 = v.distTo(b);
    if (d1 < 1e-9 || d2 < 1e-9) {
      out.add(v);
      continue;
    }
    final u1 = P((a.x - v.x) / d1, (a.y - v.y) / d1), u2 = P((b.x - v.x) / d2, (b.y - v.y) / d2);
    final phi = m.acos(u1.dot(u2).clamp(-1.0, 1.0));
    if (phi < .2 || phi > m.pi - .05) {
      out.add(v);
      continue;
    }
    final t = m.min(r / m.tan(phi / 2), m.min(d1, d2) * .5);
    final pa = P(v.x + u1.x * t, v.y + u1.y * t), pb = P(v.x + u2.x * t, v.y + u2.y * t);
    for (int s = 0; s <= steps; s++) {
      final q = s / steps, w = 1 - q;
      out.add(P(w * w * pa.x + 2 * w * q * v.x + q * q * pb.x, w * w * pa.y + 2 * w * q * v.y + q * q * pb.y));
    }
  }
  return out;
}

/// نسخة الشارع للرسم: تُقوَّس زواياه التي تحيط بزاوية قطعة مقوّسة (متحدة المركز مع الرصيف)، وغيرها يبقى 90°.
Road roadForRender(Road r, List<CornerArc> arcs) {
  if (arcs.isEmpty || r.pts.length < 3) return r;
  final n = r.pts.length;
  bool any = false;
  double rOf(int i) {
    final v = r.pts[i], a = r.pts[(i + n - 1) % n], b = r.pts[(i + 1) % n];
    final u = a - v, w = b - v;
    final cosA = u.dot(w) / (u.len * w.len + 1e-12);
    if (cosA.abs() > .75) return 0; // ليست زاوية قريبة من القائمة (45°..135°)
    for (final ar in arcs) {
      final rf = ar.r + ar.sw + r.w / 2;
      final want = rf * 1.4142;
      if ((v.distTo(ar.c) - want).abs() <= want * .35) {
        any = true;
        return rf;
      }
    }
    return 0;
  }

  final pts = roundVertices(r.pts, r.closed, rOf);
  if (!any) return r;
  return r.clone()..pts = pts;
}
