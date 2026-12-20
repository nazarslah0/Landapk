// رسم المشهد على Canvas (للشاشة وللتصدير). النصوص تُرسم بحجم بكسل ثابت.
import 'dart:convert';
import 'dart:math' as m;
import 'dart:ui';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import '../core/geom.dart';
import '../core/model.dart';
import '../core/project.dart';
import 'palette.dart';
import 'ivory.dart';

/// عرض: k بكسل لكل متر، (ox,oy) موضع نقطة الأصل بالبكسل.
class Vp {
  double k;
  double ox, oy;
  Vp(this.k, this.ox, this.oy);
  Offset w2s(P p) => Offset(p.x * k + ox, p.y * k + oy);
  P s2w(Offset o) => P((o.dx - ox) / k, (o.dy - oy) / k);
  Vp copy() => Vp(k, ox, oy);
}

/// مخزن صور مفكوكة الترميز للصور المرجعية.
class ImgStore {
  final Map<String, Image> _m = {};
  final Map<String, String> _src = {};
  Image? get(String key) => _m[key];

  Future<bool> ensure(Project pr) async {
    bool changed = false;
    for (final e in pr.images.entries) {
      if (_src[e.key] == e.value && _m.containsKey(e.key)) continue;
      try {
        final codec = await instantiateImageCodec(base64Decode(e.value));
        final fr = await codec.getNextFrame();
        _m[e.key] = fr.image;
        _src[e.key] = e.value;
        changed = true;
      } catch (_) {}
    }
    return changed;
  }
}

final Map<String, TextPainter> _tpCache = {};

TextPainter _tp(String s, double size, Color c, {bool bold = false}) {
  final key = '$s|${size.toStringAsFixed(1)}|${c.toARGB32()}|$bold';
  var t = _tpCache[key];
  if (t == null) {
    if (_tpCache.length > 800) _tpCache.clear();
    t = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: c, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, height: 1.1)),
      textDirection: TextDirection.rtl,
    )..layout();
    _tpCache[key] = t;
  }
  return t;
}

/// نص متمركز عند o بزاوية rad (يلف حول المركز).
void drawText(Canvas c, String s, Offset o, double size, Color col, {double rad = 0, bool bold = false, Color? halo}) {
  final t = _tp(s, size, col, bold: bold);
  c.save();
  c.translate(o.dx, o.dy);
  if (rad != 0) c.rotate(rad);
  final off = Offset(-t.width / 2, -t.height / 2);
  if (halo != null) {
    final h = _tp(s, size, halo, bold: bold);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      h.paint(c, off + d);
    }
  }
  t.paint(c, off);
  c.restore();
}

Size textSize(String s, double size, {bool bold = false}) {
  final t = _tp(s, size, const Color(0xFF000000), bold: bold);
  return Size(t.width, t.height);
}

/// زاوية نص مقروءة (لا مقلوبة) لاتجاه معيّن.
double readableAngle(P d) {
  var a = m.atan2(d.y, d.x);
  if (a > m.pi / 2) a -= m.pi;
  if (a < -m.pi / 2) a += m.pi;
  return a;
}

class SceneOpts {
  Pal pal;
  bool grid;
  bool paper;
  bool forExport;
  Set<int> sel;
  int? imgEdit; // id صورة في وضع التحرير
  /// معامل تكبير الخطوط والنصوص (1 للشاشة، وdpi/160 للتصدير) كي تبقى النسب كما على الشاشة.
  double ts;

  /// النمط العاجي (أرصفة طابوق، أسفلت، أشجار، إطار ولوحة جانبية).
  bool ivory;

  /// معامل تكبير أرقام الأبعاد عند التصدير.
  double ds;
  SceneOpts(this.pal, {this.grid = true, this.paper = true, this.forExport = false, this.ts = 1, Set<int>? sel, this.imgEdit, this.ivory = false, this.ds = 1}) : sel = sel ?? {};
}

Path _poly(Vp v, List<P> pts, {bool close = true}) {
  final p = Path();
  for (int i = 0; i < pts.length; i++) {
    final o = v.w2s(pts[i]);
    i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
  }
  if (close) p.close();
  return p;
}

void drawScene(Canvas c, Size size, Project pr, Vp v, SceneOpts so, ImgStore imgs) {
  final pal = so.pal;
  final ts = so.ts;
  final viewBox = Box(v.s2w(Offset.zero).x, v.s2w(Offset.zero).y, v.s2w(Offset(size.width, size.height)).x, v.s2w(Offset(size.width, size.height)).y);
  final vb = viewBox.inflate(5 / v.k);

  if (!so.forExport) {
    c.drawRect(Offset.zero & size, Paint()..color = pal.ws);
  }
  if (so.paper && pr.showPaper) drawPaper(c, pr, v, pal, so);
  if (so.grid && !so.forExport) _grid(c, size, v, pal);

  final fill = Paint()..style = PaintingStyle.fill;
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;

  // الصور
  for (final o in pr.objs.whereType<ImageObj>()) {
    if (!pr.live(o) || so.forExport) continue; // الصور المرجعية لا تُصدَّر
    final im = imgs.get(o.key);
    if (im == null) continue;
    c.save();
    final ctr = v.w2s(o.c);
    c.translate(ctr.dx, ctr.dy);
    c.rotate(o.rot * d2r);
    if (o.flip) c.scale(-1, 1);
    final dst = Rect.fromCenter(center: Offset.zero, width: o.w * v.k, height: o.h * v.k);
    c.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), dst,
        Paint()..color = Color.fromRGBO(255, 255, 255, o.opacity)..filterQuality = FilterQuality.medium);
    c.restore();
    if (so.imgEdit == o.id) {
      final cs = o.corners.map(v.w2s).toList();
      final path = Path()..moveTo(cs[0].dx, cs[0].dy);
      for (final q in cs.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      path.close();
      c.drawPath(path, stroke..color = pal.accent..strokeWidth = 1.5);
      for (final q in cs) {
        c.drawCircle(q, 8, fill..color = pal.paper);
        c.drawCircle(q, 8, stroke..color = pal.accent..strokeWidth = 2);
      }
    }
  }

  final mmW = pr.page.scale / 1000; // متر لكل 1مم على الورق
  final arcs = blockArcs(pr);
  final roads = pr.objs.whereType<Road>().where(pr.live).map((r) => roadForRender(r, arcs)).toList();
  if (so.ivory) {
    _ivoryNet(c, pr, roads, v, so, vb, mmW);
  } else {
  // الشوارع (ثلاث تمريرات: حدود، تعبئة، خط وسطي)
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    final path = _poly(v, r.pts, close: r.closed);
    final wpx = r.w * v.k;
    c.drawPath(
        path,
        stroke
          ..color = pal.stB
          ..strokeWidth = wpx + 2.4 * ts
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.miter
          ..strokeMiterLimit = 4);
  }
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    final path = _poly(v, r.pts, close: r.closed);
    c.drawPath(
        path,
        stroke
          ..color = Color(r.color ?? pal.stF.toARGB32())
          ..strokeWidth = r.w * v.k
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.miter
          ..strokeMiterLimit = 4);
  }
  // الأرصفة (فوق الشوارع كي تظهر بين البلوكات)
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    final oh = offsetConvex(h, b.w);
    if (!viewBoxHits(vb, boundsOf(oh))) continue;
    final path = _poly(v, oh);
    c.drawPath(path, fill..color = Color(b.color ?? pal.swF.toARGB32()));
    c.drawPath(path, stroke..color = pal.swB..strokeWidth = 1.2 * ts..strokeJoin = StrokeJoin.miter);
  }

  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    if (r.dots && r.w * v.k > 14 * ts) {
      final dp = Paint()
        ..style = PaintingStyle.stroke
        ..color = pal.stB.withValues(alpha: .55)
        ..strokeWidth = ts;
      final szW = m.min(r.w * v.k * .5, 16.0 * ts) / v.k;
      final spot = (pr.streetNames && r.showName && r.name.isNotEmpty) ? roadLabelSpot(r, estTextW(r.name, szW)) : null;
      for (final pl in dashPolylines(r.pts, r.closed, 8 * ts / v.k, 8 * ts / v.k, gapC: spot?.s ?? -1, gapHalf: spot == null ? 0 : estTextW(r.name, szW) / 2 + szW * .9)) {
        c.drawPath(_poly(v, pl, close: false), dp);
      }
    }
    if (pr.streetNames && r.showName && r.name.isNotEmpty) _roadName(c, r, v, pal, ts);
  }

  }

  // القطع
  for (final p in pr.plots) {
    if (!pr.live(p) || !viewBoxHits(vb, p.bounds)) continue;
    final path = _poly(v, p.pts);
    c.drawPath(path, fill..color = Color(p.fill ?? pal.plotF.toARGB32()));
    c.drawPath(path, stroke..color = Color(p.border ?? pal.plotB.toARGB32())..strokeWidth = so.ivory ? m.max(1.4 * ts, .26 * mmW * v.k) : 1.4 * ts..strokeJoin = StrokeJoin.miter);
  }
  for (final p in pr.plots) {
    if (!pr.live(p) || !viewBoxHits(vb, p.bounds)) continue;
    _plotLabels(c, p, v, pal, ts, pr.showArea, pr.showEdges, so.forExport, so.forExport ? so.ds : 1.0, so.ivory);
  }

  // الأشجار: تلقائية على الأرصفة (النمط العاجي) + اليدوية
  if (so.ivory) {
    for (final t in _cachedTrees(pr, 2.0 * mmW)) {
      if (viewBoxHits(vb, Box(t.c.x - t.r, t.c.y - t.r, t.c.x + t.r, t.c.y + t.r))) drawTree(c, v.w2s(t.c), t.r * v.k);
    }
  }
  for (final t in pr.objs.whereType<Tree>()) {
    if (pr.live(t) && viewBoxHits(vb, t.bounds)) drawTree(c, v.w2s(t.c), t.r * v.k);
  }

  // خطوط ودوائر
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Line) {
      c.drawPath(_poly(v, o.pts, close: o.closed), stroke..color = Color(o.color ?? pal.text.toARGB32())..strokeWidth = o.lw * ts..strokeCap = StrokeCap.round);
    } else if (o is CircleObj) {
      final ctr = v.w2s(o.c);
      c.drawCircle(ctr, o.r * v.k, stroke..color = Color(o.color ?? pal.circle.toARGB32())..strokeWidth = 1.4 * ts);
    }
  }
  // أبعاد ونصوص
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Dim) {
      _dim(c, o, v, pal, ts, so.forExport ? so.ds : 1.0, so.ivory);
    } else if (o is TextObj) {
      final px = m.max(7.0 * ts, o.fs * v.k);
      drawText(c, o.s, v.w2s(o.p), px, Color(o.color ?? pal.text.toARGB32()), rad: o.rot * d2r, bold: o.bold);
    } else if (o is Compass) {
      final col = Color(o.color ?? pal.text.toARGB32());
      final shaft = Paint()
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true
        ..color = col
        ..strokeWidth = 1.6 * ts
        ..strokeCap = StrokeCap.round;
      final fillA = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = col;
      final px = m.max(7.0 * ts, o.fs * v.k);
      for (int i = 0; i < 4; i++) {
        c.drawLine(v.w2s(o.c), v.w2s(o.tip(i)), shaft);
        final h = o.head(i).map(v.w2s).toList();
        c.drawPath(Path()..moveTo(h[0].dx, h[0].dy)..lineTo(h[1].dx, h[1].dy)..lineTo(h[2].dx, h[2].dy)..close(), fillA);
        drawText(c, Compass.names[i], v.w2s(o.labelAt(i)), px, col, bold: true);
      }
      c.drawCircle(v.w2s(o.c), 3 * ts, fillA);
    }
  }

  if (so.ivory && so.forExport && so.paper) {
    final pg = pr.page;
    ivoryDecor(CanvasGx(c, v.w2s(P(pg.ox, pg.oy)), v.k * mmW), pr, pal, pg.wMm, pg.hMm);
  }

  // التحديد
  if (!so.forExport) {
    final lines = Paint()
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true
      ..color = pal.sel
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.butt;
    for (final id in so.sel) {
      final o = pr.byId(id);
      if (o == null) continue;
      if (o is Plot) {
        c.drawPath(_poly(v, o.pts), lines);
      } else if (o is Road) {
        c.drawPath(_poly(v, o.pts, close: o.closed), lines..strokeWidth = 2.2);
        for (final q in o.pts) {
          c.drawCircle(v.w2s(q), 4, fill..color = pal.sel);
        }
      } else if (o is Line) {
        c.drawPath(_poly(v, o.pts, close: o.closed), lines..strokeWidth = 3);
      } else if (o is CircleObj) {
        c.drawCircle(v.w2s(o.c), o.r * v.k, lines);
      } else if (o is Dim) {
        final l = o.line;
        c.drawLine(v.w2s(l[0]), v.w2s(l[1]), lines..strokeWidth = 3);
      } else if (o is Compass) {
        final b = o.bounds;
        c.drawRect(Rect.fromPoints(v.w2s(P(b.x0, b.y0)), v.w2s(P(b.x1, b.y1))), lines..strokeWidth = 1.5);
      } else if (o is Tree) {
        c.drawCircle(v.w2s(o.c), o.r * v.k, lines);
      } else if (o is TextObj) {
        final px = m.max(7.0, o.fs * v.k);
        final sz = textSize(o.s, px);
        final ct = v.w2s(o.p);
        c.drawRect(Rect.fromCenter(center: ct, width: sz.width + 8, height: sz.height + 6), lines..strokeWidth = 1.5);
      }
    }
    // مقابض رؤوس عند تحديد قطعة واحدة
    if (so.sel.length == 1) {
      final o = pr.byId(so.sel.first);
      if (o is Plot) {
        for (final q in o.pts) {
          final s = v.w2s(q);
          c.drawRect(Rect.fromCenter(center: s, width: 11, height: 11), fill..color = pal.paper);
          c.drawRect(Rect.fromCenter(center: s, width: 11, height: 11), stroke..color = pal.sel..strokeWidth = 2);
        }
      }
    }
    // مقابض التحجيم من زوايا إطار المحدد
    final sh = scaleHandles(pr, so.sel, v);
    if (sh != null) {
      c.drawRect(sh.box, Paint()..style = PaintingStyle.stroke..color = pal.sel.withValues(alpha: .7)..strokeWidth = 1.2);
      final fillP = Paint()..color = pal.sel;
      final edgeP = Paint()..style = PaintingStyle.stroke..color = pal.paper..strokeWidth = 2;
      for (int i = 0; i < sh.handles.length; i++) {
        final h = sh.handles[i];
        if (h == null) continue;
        if (i < 4) {
          c.drawCircle(h, 10, fillP);
          c.drawCircle(h, 10, edgeP);
          c.drawCircle(h, 3, Paint()..color = pal.paper);
        } else if (i != 6) {
          // مقبض حافة: شريط عمودي (العرض: 4 و7) أو أفقي (الطول: 5 و8)
          final horiz = i == 4 || i == 7;
          final rr = RRect.fromRectAndRadius(
              Rect.fromCenter(center: h, width: horiz ? 9 : 24, height: horiz ? 24 : 9), const Radius.circular(4.5));
          c.drawRRect(rr, fillP);
          c.drawRRect(rr, edgeP);
        } else {
          // زر التدوير: دائرة بسهم دائري
          c.drawLine(Offset(sh.box.left - 18, sh.box.top - 18), h, Paint()..color = pal.sel.withValues(alpha: .6)..strokeWidth = 1.2);
          c.drawCircle(h, 13, fillP);
          c.drawCircle(h, 13, edgeP);
          final wp = Paint()..style = PaintingStyle.stroke..color = pal.paper..strokeWidth = 2;
          c.drawArc(Rect.fromCircle(center: h, radius: 6), -0.6, 4.6, false, wp);
          final ea = -0.6 + 4.6;
          final endP = h + Offset(m.cos(ea), m.sin(ea)) * 6;
          final tan = Offset(-m.sin(ea), m.cos(ea)), nor = Offset(m.cos(ea), m.sin(ea));
          final path = Path()
            ..moveTo(endP.dx + tan.dx * 5, endP.dy + tan.dy * 5)
            ..lineTo(endP.dx + nor.dx * 3.5, endP.dy + nor.dy * 3.5)
            ..lineTo(endP.dx - nor.dx * 3.5, endP.dy - nor.dy * 3.5)
            ..close();
          c.drawPath(path, Paint()..color = pal.paper);
        }
      }
    }
  }
}

bool viewBoxHits(Box vb, Box b) => vb.hits(b);

void _grid(Canvas c, Size s, Vp v, Pal pal) {
  double step = 1;
  while (step * v.k < 18) {
    step *= 5;
  }
  while (step * v.k > 120) {
    step /= 5;
  }
  final p0 = v.s2w(Offset.zero), p1 = v.s2w(Offset(s.width, s.height));
  final paint = Paint()
    ..color = pal.grid
    ..strokeWidth = 1;
  for (double x = (p0.x / step).floorToDouble() * step; x <= p1.x; x += step) {
    final sx = x * v.k + v.ox;
    c.drawLine(Offset(sx, 0), Offset(sx, s.height), paint);
  }
  for (double y = (p0.y / step).floorToDouble() * step; y <= p1.y; y += step) {
    final sy = y * v.k + v.oy;
    c.drawLine(Offset(0, sy), Offset(s.width, sy), paint);
  }
}

void _roadName(Canvas c, Road r, Vp v, Pal pal, double ts) {
  // أطول مقطع
  P? best;
  P? bd;
  double bl = 0;
  final segs = r.segs;
  for (final s in segs) {
    final l = s[0].distTo(s[1]);
    if (l > bl) {
      bl = l;
      best = mid(s[0], s[1]);
      bd = s[1] - s[0];
    }
  }
  if (best == null || bd == null) return;
  final px = m.min(r.w * v.k * .5, 16.0 * ts);
  if (px < 8 * ts) return;
  final tw = textSize(r.name, px).width;
  if (tw > bl * v.k * .9) return;
  drawText(c, r.name, v.w2s(best), px, pal.text, rad: readableAngle(bd));
}

void _plotLabels(Canvas c, Plot p, Vp v, Pal pal, double ts, bool showArea, bool showEdges, bool force, double ds, bool ivory) {
  final b = p.bounds;
  // الأبعاد بما يكافئ بكسلات الشاشة، كي تتطابق قرارات الإظهار بين الشاشة والتصدير.
  final wpx = b.w * v.k / ts, hpx = b.h * v.k / ts;
  if (!force && (wpx < 18 || hpx < 14)) return;
  final ctr = v.w2s(areaCentroid(p.pts));
  final fs0 = (12.0 * p.fs).clamp(8.0, 22.0);
  final numSz = fs0 * 1.15 * ts;
  final tsz = textSize(p.no, numSz, bold: true);
  final r = m.max(tsz.width, tsz.height) / 2 + numSz * .32; // نصف قطر الدائرة
  final withCircle = wpx >= 28 && hpx >= 24 && (2 * r / ts) < m.min(wpx, hpx) * .9;
  final areaSz = fs0 * .8 * ts;
  final areaH = areaSz * 1.1;
  final gap = fs0 * .25 * ts;
  final plain = p.plain;
  final showAreaNow = showArea && (plain ? (hpx > 28 && wpx > 44) : (hpx > 48 && wpx > 44));
  final blockH = showAreaNow ? 2 * r + gap + areaH : 2 * r;
  final cc = Offset(ctr.dx, ctr.dy - blockH / 2 + r);
  if (plain) {
    if (showAreaNow) drawText(c, p.areaText, ctr, areaSz * 1.15, pal.text.withValues(alpha: .85));
  } else {
  if (withCircle) {
    c.drawCircle(
        cc,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true
          ..color = Color(p.circleColor ?? pal.circle.toARGB32())
          ..strokeWidth = 1.2 * ts);
  }
  drawText(c, p.no, cc, numSz, pal.text, bold: true);
  if (showAreaNow) {
    drawText(c, p.areaText, Offset(ctr.dx, cc.dy + r + gap + areaH / 2), areaSz, pal.text.withValues(alpha: .8));
  }
  }
  // عند التصدير تُكتب أطوال أضلاع كل قطعة دائماً (الطول والعرض)
  if (force || (showEdges && wpx > 70 && hpx > 50)) {
    final cen = vcenter(p.pts);
    for (int i = 0; i < p.pts.length; i++) {
      final a = p.pts[i], q = p.pts[(i + 1) % p.pts.length];
      final lpx = a.distTo(q) * v.k / ts;
      if (lpx < (force ? 12 : 46)) continue;
      final mp = mid(a, q);
      var n = (q - a).unit.perp;
      if (n.dot(mp - cen) < 0) n = -n;
      final str = p.edgeText(i);
      var sz = fs0 * .75 * ts * ds * (ivory ? 1.15 : 1.0);
      if (force) {
        final tw = textSize(str, sz, bold: ivory).width;
        final avail = a.distTo(q) * v.k * .92;
        if (tw > avail) {
          sz *= avail / tw;
          if (sz < fs0 * .75 * ts * .6) continue;
        }
      }
      final pos = v.w2s(mp) - Offset(n.x, n.y) * (sz * .55 + .5 * ts);
      drawText(c, str, pos, sz, pal.dim, rad: readableAngle(q - a), bold: ivory);
    }
  }
}

void _dim(Canvas c, Dim d, Vp v, Pal pal, double ts, double ds, bool ivory) {
  final l = d.line;
  final paint = Paint()
    ..color = pal.dim
    ..strokeWidth = ts
    ..style = PaintingStyle.stroke;
  c.drawLine(v.w2s(d.a), v.w2s(l[0]), paint);
  c.drawLine(v.w2s(d.b), v.w2s(l[1]), paint);
  c.drawLine(v.w2s(l[0]), v.w2s(l[1]), paint);
  final u = (d.b - d.a).unit;
  for (final e in [[l[0], u], [l[1], -u]]) {
    final p0 = v.w2s(e[0]);
    final dir = e[1];
    final dv = Offset(dir.x, dir.y), pv = Offset(-dir.y, dir.x);
    c.drawLine(p0, p0 + dv * 8 * ts + pv * 3 * ts, paint);
    c.drawLine(p0, p0 + dv * 8 * ts - pv * 3 * ts, paint);
  }
  drawText(c, fmtNum(d.length), v.w2s(mid(l[0], l[1])) - Offset(0, 8 * ts * ds), 10 * ts * ds, pal.dim, rad: readableAngle(d.b - d.a), bold: ivory);
}

/// إطار الورقة وشكلها.
void drawPaper(Canvas c, Project pr, Vp v, Pal pal, SceneOpts so) {
  final pg = pr.page;
  final a = v.w2s(P(pg.ox, pg.oy)), b = v.w2s(P(pg.ox + pg.wM, pg.oy + pg.hM));
  final r = Rect.fromPoints(a, b);
  if (so.ivory) {
    if (!so.forExport) c.drawRect(r.shift(const Offset(3, 4)), Paint()..color = const Color(0x22000000));
    c.drawRect(
        r,
        Paint()
          ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [const Color(0xFFFFFBF0), pal.paper, const Color(0xFFF6EEDA)], [0, .5, 1]));
    if (!so.forExport) c.drawRect(r, Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = 1.0);
    return;
  }
  if (!so.forExport) {
    c.drawRect(r.shift(const Offset(3, 4)), Paint()..color = const Color(0x22000000));
    c.drawRect(r, Paint()..color = pal.paper);
  }
  c.drawRect(r, Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = (so.forExport ? 1.6 : 1.0) * so.ts);
  if (pg.frame) {
    final mg = 10 * pg.scale / 1000 * v.k; // هامش 10مم على الورق
    c.drawRect(r.deflate(mg), Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = (so.forExport ? 2.4 : 1.6) * so.ts);
    final mmPx = pg.scale / 1000 * v.k; // بكسل لكل 1مم ورقي
    if (pg.titleBlock) {
      final tw = 90 * mmPx, th = 22 * mmPx;
      final tr = Rect.fromLTWH(r.right - mg - tw, r.bottom - mg - th, tw, th);
      final lp = Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = (so.forExport ? 1.6 : 1.0) * so.ts;
      c.drawRect(tr, lp);
      c.drawLine(Offset(tr.left, tr.top + th / 2), Offset(tr.right, tr.top + th / 2), lp);
      drawText(c, pr.name, Offset(tr.center.dx, tr.top + th / 4), 5 * mmPx, pal.text, bold: true);
      drawText(c, '1:${pg.scale.round()}  •  ${pg.size}', Offset(tr.center.dx, tr.top + th * .75), 4 * mmPx, pal.text);
    }
    if (pg.north) {
      final cx = r.left + mg + 14 * mmPx, cy = r.top + mg + 16 * mmPx, h = 12 * mmPx;
      final path = Path()
        ..moveTo(cx, cy - h)
        ..lineTo(cx + h * .35, cy + h * .6)
        ..lineTo(cx, cy + h * .3)
        ..lineTo(cx - h * .35, cy + h * .6)
        ..close();
      c.drawPath(path, Paint()..color = pal.text);
      drawText(c, 'N', Offset(cx, cy - h - 4 * mmPx), 5 * mmPx, pal.text, bold: true);
    }
    if (pg.bar) {
      // مقياس رسم 50م
      final len = 50 * v.k;
      final x0 = r.left + mg + 10 * mmPx, y0 = r.bottom - mg - 8 * mmPx;
      final lp = Paint()..color = pal.text..strokeWidth = (so.forExport ? 2.4 : 1.5) * so.ts;
      c.drawLine(Offset(x0, y0), Offset(x0 + len, y0), lp);
      for (int i = 0; i <= 5; i++) {
        c.drawLine(Offset(x0 + len * i / 5, y0 - 3 * mmPx), Offset(x0 + len * i / 5, y0), lp);
      }
      drawText(c, '50 م', Offset(x0 + len / 2, y0 - 6 * mmPx), 4 * mmPx, pal.text);
    }
  }
}

/// مقابض المحدد (8 نقاط تحجيم + تدوير): 0..3 زوايا (متناسب) tl,tr,br,bl — 4 يمين و7 يسار (العرض فقط) —
/// 5 أسفل و8 أعلى (الطول فقط) — 6 زر التدوير. قد يكون بعضها null إن كان المحدد صغيراً.
class ScaleHandles {
  final Rect box;
  final List<Offset?> handles;
  final List<P> corners; // tl,tr,br,bl بالمتر
  ScaleHandles(this.box, this.handles, this.corners);

  int? hit(Offset s, [double r = 20]) {
    for (int i = handles.length - 1; i >= 0; i--) {
      final h = handles[i];
      if (h != null && (h - s).distance < r) return i;
    }
    return null;
  }
}

ScaleHandles? scaleHandles(Project pr, Set<int> sel, Vp v) {
  Box? b;
  for (final o in pr.objsOf(sel)) {
    if (o is ImageObj || !pr.free(o)) continue;
    b = b == null ? o.bounds : b.union(o.bounds);
  }
  if (b == null) return null;
  final a = v.w2s(P(b.x0, b.y0)), d = v.w2s(P(b.x1, b.y1));
  final box = Rect.fromPoints(a, d);
  const g = 18.0;
  final hs = <Offset?>[
    Offset(box.left - g, box.top - g),
    Offset(box.right + g, box.top - g),
    Offset(box.right + g, box.bottom + g),
    Offset(box.left - g, box.bottom + g),
    box.height >= 44 ? Offset(box.right + g, box.center.dy) : null,
    box.width >= 44 ? Offset(box.center.dx, box.bottom + g) : null,
    Offset(box.left - g, box.top - g - 40), // زر التدوير فوق الزاوية العليا اليسرى
    box.height >= 44 ? Offset(box.left - g, box.center.dy) : null, // 7: منتصف اليسار (العرض)
    box.width >= 44 ? Offset(box.center.dx, box.top - g) : null, // 8: منتصف الأعلى (الطول)
  ];
  return ScaleHandles(box, hs, [P(b.x0, b.y0), P(b.x1, b.y0), P(b.x1, b.y1), P(b.x0, b.y1)]);
}

/// أقصى حجم آمن للصورة (بكسل كلي) كي لا تنفد الذاكرة.
double safeDpi(Project pr, double wantDpi, double maxPixels) {
  final pg = pr.page;
  final mm2 = pg.wMm * pg.hMm;
  final cap = m.sqrt(maxPixels / mm2) * 25.4;
  return m.min(wantDpi, cap);
}

/// يرسم الورقة (أو جزءاً منها tile بالبكسل) إلى صورة بدقة dpi. النسب مطابقة للشاشة تماماً.
Future<Image> renderSheet(Project pr, Pal pal, ImgStore imgs, {double dpi = 150, Rect? tile}) async {
  final pg = pr.page;
  final pxPerMm = dpi / 25.4;
  final k = pxPerMm * 1000 / pg.scale; // بكسل لكل متر
  final w = (pg.wMm * pxPerMm).round(), h = (pg.hMm * pxPerMm).round();
  final t = tile ?? Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  final rec = PictureRecorder();
  final c = Canvas(rec);
  c.clipRect(Rect.fromLTWH(0, 0, t.width, t.height));
  c.translate(-t.left, -t.top);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = pal.paper);
  final v = Vp(k, -pg.ox * k, -pg.oy * k);
  final so = SceneOpts(pal, grid: false, paper: true, forExport: true, ts: dpi / 160, ivory: pr.style == 'ivory' && !pr.printBW, ds: pr.dimScale);
  drawScene(c, Size(w.toDouble(), h.toDouble()), pr, v, so, imgs);
  return rec.endRecording().toImage(t.width.round(), t.height.round());
}


/// رسم شجرة (تاج بفصوص وتدرج وظل) بنصف قطر rPx بكسل.
void drawTree(Canvas c, Offset o, double rPx) {
  if (rPx < .6) return;
  if (rPx < 2.5) {
    c.drawCircle(o, rPx, Paint()..color = const Color(0xFF3E9A47));
    return;
  }
  final seed = ((o.dx * 7 + o.dy * 13).abs() % 60) * m.pi / 180;
  c.drawCircle(o + Offset(rPx * .22, rPx * .3), rPx * .95, Paint()..color = const Color(0x33000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, rPx * .22));
  final lobe = Paint()..color = const Color(0xFF2F8A3C);
  for (int i = 0; i < 6; i++) {
    final a = seed + i * m.pi / 3;
    c.drawCircle(o + Offset(m.cos(a), m.sin(a)) * rPx * .6, rPx * .5, lobe);
  }
  c.drawCircle(
      o,
      rPx * .86,
      Paint()
        ..shader = ui.Gradient.radial(o + Offset(-rPx * .25, -rPx * .3), rPx * 1.1, const [Color(0xFF7BC36E), Color(0xFF3E9A47), Color(0xFF1F6B2E)], const [0, .55, 1]));
  c.drawCircle(o + Offset(-rPx * .28, -rPx * .32), rPx * .3, Paint()..color = const Color(0x669AD68C));
}

/// شبكة الشوارع والأرصفة بالنمط العاجي: أسفلت ← خط وسط (بفجوة لاسم الشارع) ← أرصفة طابوق وبردورة ← أسماء.
void _ivoryNet(Canvas c, Project pr, List<Road> roads, Vp v, SceneOpts so, Box vb, double mmW) {
  final pal = so.pal, ts = so.ts;
  final mmPx = v.k * mmW;
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    c.drawPath(
        _poly(v, r.pts, close: r.closed),
        stroke
          ..color = Color(r.color ?? pal.stF.toARGB32())
          ..strokeWidth = r.w * v.k
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.miter
          ..strokeMiterLimit = 4);
  }
  final spots = <Road, RoadLabelSpot?>{};
  final sizes = <Road, double>{};
  for (final r in roads) {
    final szW = m.min(r.w * .5, 2.9 * mmW);
    sizes[r] = szW;
    final want = pr.streetNames && r.showName && r.name.isNotEmpty && szW * v.k >= 6 * ts;
    spots[r] = want ? roadLabelSpot(r, estTextW(r.name, szW, bold: true)) : null;
  }
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds) || !r.dots || r.w * mmPx / mmW < 14 * ts) continue;
    final sp = spots[r];
    final dp = Paint()
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true
      ..strokeCap = StrokeCap.butt
      ..color = pal.roadLine
      ..strokeWidth = m.max(.8 * ts, .32 * mmPx);
    final half = sp == null ? 0.0 : estTextW(r.name, sizes[r]!, bold: true) / 2 + sizes[r]! * .9;
    for (final pl in dashPolylines(r.pts, r.closed, 2.4 * mmW, 1.8 * mmW, gapC: sp?.s ?? -1, gapHalf: half)) {
      c.drawPath(_poly(v, pl, close: false), dp);
    }
  }
  // الأرصفة
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    final oh = offsetConvex(h, b.w);
    if (!viewBoxHits(vb, boundsOf(oh))) continue;
    final outer = oh;
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(_poly(v, outer), Offset.zero)
      ..addPath(_poly(v, h), Offset.zero);
    final base = Color(b.color ?? pal.swF.toARGB32());
    c.drawPath(ring, Paint()..style = PaintingStyle.fill..isAntiAlias = true..color = base);
    final brickPx = 1.1 * mmPx;
    if (brickPx >= 2.2) {
      c.save();
      c.clipPath(ring, doAntiAlias: true);
      final seg = Path();
      final box = boundsOf(outer);
      final vis = Box(m.max(box.x0, vb.x0), m.max(box.y0, vb.y0), m.min(box.x1, vb.x1), m.min(box.y1, vb.y1));
      if (vis.x1 > vis.x0 && vis.y1 > vis.y0) {
        for (final l in brickLines(vis, 1.8 * mmW, 1.1 * mmW)) {
          final a = v.w2s(l[0]), d = v.w2s(l[1]);
          seg.moveTo(a.dx, a.dy);
          seg.lineTo(d.dx, d.dy);
        }
        c.drawPath(seg, stroke..color = Color.lerp(base, const Color(0xFFFFFFFF), .5)!..strokeWidth = m.max(.6 * ts, .13 * mmPx)..strokeCap = StrokeCap.butt);
      }
      c.restore();
    }
    // البردورة: خط أبيض ثم شرائط برتقالية متقطعة، وخط رفيع أبيض على الحد الداخلي
    final cw = m.max(1.0 * ts, .55 * mmPx);
    final op = _poly(v, outer);
    c.drawPath(op, stroke..color = const Color(0xFFFFFFFF)..strokeWidth = cw..strokeJoin = StrokeJoin.round);
    final orange = Paint()
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true
      ..color = pal.curb
      ..strokeWidth = cw;
    for (final pl in dashPolylines(outer, true, 1.5 * mmW, 1.5 * mmW)) {
      c.drawPath(_poly(v, pl, close: false), orange);
    }
    c.drawPath(_poly(v, h), stroke..color = const Color(0xFFFFFFFF)..strokeWidth = m.max(.6 * ts, .35 * mmPx));
  }
  // أسماء الشوارع
  for (final r in roads) {
    final sp = spots[r];
    if (sp == null || !viewBoxHits(vb, r.bounds)) continue;
    drawText(c, r.name, v.w2s(sp.pos), sizes[r]! * v.k, pal.roadLine, rad: readableAngle(sp.dir), bold: true);
  }
}

/// تنفيذ Gx على Canvas: وحداته مم ورقية؛ o موضع أعلى يسار الورقة، s بكسل لكل مم.
class CanvasGx extends Gx {
  final Canvas c;
  final Offset o;
  final double s;
  CanvasGx(this.c, this.o, this.s);
  Offset _p(double x, double y) => Offset(o.dx + x * s, o.dy + y * s);
  Paint _f(Color col) => Paint()..style = PaintingStyle.fill..isAntiAlias = true..color = col;
  Paint _s(Color col, double sw) => Paint()..style = PaintingStyle.stroke..isAntiAlias = true..color = col..strokeWidth = sw * s;

  @override
  void rrect(double x, double y, double w, double h, double r, {Color? fill, Color? stroke, double sw = .2}) {
    final rr = RRect.fromRectAndRadius(Rect.fromLTWH(o.dx + x * s, o.dy + y * s, w * s, h * s), Radius.circular(r * s));
    if (fill != null) c.drawRRect(rr, _f(fill));
    if (stroke != null) c.drawRRect(rr, _s(stroke, sw));
  }

  @override
  void circle(double cx, double cy, double r, {Color? fill, Color? stroke, double sw = .2}) {
    if (fill != null) c.drawCircle(_p(cx, cy), r * s, _f(fill));
    if (stroke != null) c.drawCircle(_p(cx, cy), r * s, _s(stroke, sw));
  }

  @override
  void poly(List<P> pts, {Color? fill, Color? stroke, double sw = .2, bool close = true}) {
    final path = Path();
    for (int i = 0; i < pts.length; i++) {
      final q = _p(pts[i].x, pts[i].y);
      i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
    }
    if (close) path.close();
    if (fill != null) c.drawPath(path, _f(fill));
    if (stroke != null) c.drawPath(path, _s(stroke, sw)..strokeJoin = StrokeJoin.round);
  }

  @override
  void line(double x0, double y0, double x1, double y1, Color col, double sw, {double? dash}) {
    final p = _s(col, sw);
    if (dash == null) {
      c.drawLine(_p(x0, y0), _p(x1, y1), p);
      return;
    }
    final a = _p(x0, y0), b = _p(x1, y1);
    final d = b - a, len = d.distance;
    if (len < 1e-6) return;
    final u = d / len;
    final on = dash * s;
    for (double t = 0; t < len; t += 2 * on) {
      c.drawLine(a + u * t, a + u * m.min(t + on, len), p);
    }
  }

  @override
  void text(String str, double cx, double cy, double size, Color col, {bool bold = false, double rotDeg = 0}) =>
      drawText(c, str, _p(cx, cy), size * s, col, rad: rotDeg * d2r, bold: bold);

  @override
  double textW(String str, double size, {bool bold = false}) => textSize(str, size * s, bold: bold).width / s;

  @override
  void tree(double cx, double cy, double r) => drawTree(c, _p(cx, cy), r * s);
}


int _treeSig = 0;
List<TreeSpot> _treeCache = const [];

/// الأشجار التلقائية مع تخزين مؤقت (تُعاد فقط عند تغيّر القطع/الأرصفة/الإعدادات).
List<TreeSpot> _cachedTrees(Project pr, double maxR) {
  var h = Object.hash(pr.autoTrees, pr.treeGap, maxR, pr.blocks.length);
  for (final b in pr.blocks) {
    h = Object.hash(h, b.w, Object.hashAll(b.ids));
  }
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    h = Object.hash(h, Object.hashAll(p.pts.map((q) => Object.hash(q.x, q.y))));
  }
  if (h != _treeSig) {
    _treeSig = h;
    _treeCache = autoTrees(pr, maxR: maxR);
  }
  return _treeCache;
}
