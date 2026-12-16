// رسم المشهد على Canvas (للشاشة وللتصدير). النصوص تُرسم بحجم بكسل ثابت.
import 'dart:convert';
import 'dart:math' as m;
import 'dart:ui';
import 'package:flutter/painting.dart';
import '../core/geom.dart';
import '../core/model.dart';
import '../core/project.dart';
import 'palette.dart';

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
  SceneOpts(this.pal, {this.grid = true, this.paper = true, this.forExport = false, Set<int>? sel, this.imgEdit}) : sel = sel ?? {};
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
    if (!pr.live(o)) continue;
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

  // الأرصفة
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    final oh = offsetConvex(h, b.w);
    if (!viewBoxHits(vb, boundsOf(oh))) continue;
    final path = _poly(v, oh);
    c.drawPath(path, fill..color = Color(b.color ?? pal.swF.toARGB32()));
    c.drawPath(path, stroke..color = pal.swB..strokeWidth = 1.2..strokeJoin = StrokeJoin.miter);
  }

  // الشوارع (ثلاث تمريرات: حدود، تعبئة، خط وسطي)
  final roads = pr.objs.whereType<Road>().where(pr.live).toList();
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    final path = _poly(v, r.pts, close: r.closed);
    final wpx = r.w * v.k;
    c.drawPath(
        path,
        stroke
          ..color = pal.stB
          ..strokeWidth = wpx + 2.4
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
  for (final r in roads) {
    if (!viewBoxHits(vb, r.bounds)) continue;
    if (r.dots && r.w * v.k > 14) {
      final dp = Paint()
        ..style = PaintingStyle.stroke
        ..color = pal.stB.withValues(alpha: .55)
        ..strokeWidth = 1;
      _dashed(c, r.pts.map(v.w2s).toList(), r.closed, dp, 8, 8);
    }
    if (pr.streetNames && r.showName && r.name.isNotEmpty) _roadName(c, r, v, pal);
  }

  // القطع
  for (final p in pr.plots) {
    if (!pr.live(p) || !viewBoxHits(vb, p.bounds)) continue;
    final path = _poly(v, p.pts);
    c.drawPath(path, fill..color = Color(p.fill ?? pal.plotF.toARGB32()));
    c.drawPath(path, stroke..color = Color(p.border ?? pal.plotB.toARGB32())..strokeWidth = 1.4..strokeJoin = StrokeJoin.miter);
  }
  for (final p in pr.plots) {
    if (!pr.live(p) || !viewBoxHits(vb, p.bounds)) continue;
    _plotLabels(c, p, v, pal);
  }

  // خطوط ودوائر
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Line) {
      c.drawPath(_poly(v, o.pts, close: o.closed), stroke..color = Color(o.color ?? pal.text.toARGB32())..strokeWidth = o.lw..strokeCap = StrokeCap.round);
    } else if (o is CircleObj) {
      final ctr = v.w2s(o.c);
      c.drawCircle(ctr, o.r * v.k, stroke..color = Color(o.color ?? pal.circle.toARGB32())..strokeWidth = 1.4);
    }
  }
  // أبعاد ونصوص
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Dim) {
      _dim(c, o, v, pal);
    } else if (o is TextObj) {
      final px = m.max(7.0, o.fs * v.k);
      drawText(c, o.s, v.w2s(o.p), px, Color(o.color ?? pal.text.toARGB32()), rad: o.rot * d2r, bold: o.bold);
    }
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

void _dashed(Canvas c, List<Offset> pts, bool closed, Paint p, double on, double off) {
  final n = closed ? pts.length : pts.length - 1;
  for (int i = 0; i < n; i++) {
    final a = pts[i], b = pts[(i + 1) % pts.length];
    final d = b - a, len = d.distance;
    if (len < 1) continue;
    final u = d / len;
    double t = 0;
    while (t < len) {
      final e = m.min(t + on, len);
      c.drawLine(a + u * t, a + u * e, p);
      t += on + off;
    }
  }
}

void _roadName(Canvas c, Road r, Vp v, Pal pal) {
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
  final px = m.min(r.w * v.k * .5, 16.0);
  if (px < 8) return;
  final tw = textSize(r.name, px).width;
  if (tw > bl * v.k * .9) return;
  drawText(c, r.name, v.w2s(best), px, pal.text, rad: readableAngle(bd));
}

void _plotLabels(Canvas c, Plot p, Vp v, Pal pal) {
  final b = p.bounds;
  final wpx = b.w * v.k, hpx = b.h * v.k;
  if (wpx < 22 || hpx < 16) return;
  final ctr = v.w2s(areaCentroid(p.pts));
  final base = 12.0 * p.fs;
  final fsPx = base.clamp(8.0, 22.0);
  drawText(c, p.no, ctr - Offset(0, fsPx * .65), fsPx * 1.15, pal.text, bold: true);
  if (hpx > 36 && wpx > 50) {
    drawText(c, p.areaText, ctr + Offset(0, fsPx * .7), fsPx * .8, pal.text.withValues(alpha: .75));
  }
  if (wpx > 70 && hpx > 50) {
    final cc = vcenter(p.pts);
    for (int i = 0; i < p.pts.length; i++) {
      final a = p.pts[i], q = p.pts[(i + 1) % p.pts.length];
      final lpx = a.distTo(q) * v.k;
      if (lpx < 46) continue;
      final mp = mid(a, q);
      var n = (q - a).unit.perp;
      if (n.dot(mp - cc) < 0) n = -n;
      final pos = v.w2s(mp) - Offset(n.x, n.y) * (fsPx * .55 + 3);
      drawText(c, p.edgeText(i), pos, fsPx * .75, pal.text, rad: readableAngle(q - a));
    }
  }
}

void _dim(Canvas c, Dim d, Vp v, Pal pal) {
  final l = d.line;
  final paint = Paint()
    ..color = pal.dim
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;
  c.drawLine(v.w2s(d.a), v.w2s(l[0]), paint);
  c.drawLine(v.w2s(d.b), v.w2s(l[1]), paint);
  c.drawLine(v.w2s(l[0]), v.w2s(l[1]), paint);
  final u = (d.b - d.a).unit;
  for (final e in [[l[0], u], [l[1], -u]]) {
    final p0 = v.w2s(e[0] as P);
    final dir = e[1] as P;
    final dv = Offset(dir.x, dir.y), pv = Offset(-dir.y, dir.x);
    c.drawLine(p0, p0 + dv * 8 + pv * 3, paint);
    c.drawLine(p0, p0 + dv * 8 - pv * 3, paint);
  }
  drawText(c, '${fmtNum(d.length)}', v.w2s(mid(l[0], l[1])) - Offset(0, 8), 10, pal.dim, rad: readableAngle(d.b - d.a));
}

/// إطار الورقة وشكلها.
void drawPaper(Canvas c, Project pr, Vp v, Pal pal, SceneOpts so) {
  final pg = pr.page;
  final a = v.w2s(P(pg.ox, pg.oy)), b = v.w2s(P(pg.ox + pg.wM, pg.oy + pg.hM));
  final r = Rect.fromPoints(a, b);
  if (!so.forExport) {
    c.drawRect(r.shift(const Offset(3, 4)), Paint()..color = const Color(0x22000000));
    c.drawRect(r, Paint()..color = pal.paper);
  }
  c.drawRect(r, Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = so.forExport ? 2 : 1);
  if (pg.frame) {
    final mg = 10 * pg.scale / 1000 * v.k; // هامش 10مم على الورق
    c.drawRect(r.deflate(mg), Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = so.forExport ? 3 : 1.6);
    final mmPx = pg.scale / 1000 * v.k; // بكسل لكل 1مم ورقي
    if (pg.titleBlock) {
      final tw = 90 * mmPx, th = 22 * mmPx;
      final tr = Rect.fromLTWH(r.right - mg - tw, r.bottom - mg - th, tw, th);
      final lp = Paint()..style = PaintingStyle.stroke..color = pal.paperLine..strokeWidth = so.forExport ? 2 : 1;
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
      final lp = Paint()..color = pal.text..strokeWidth = so.forExport ? 3 : 1.5;
      c.drawLine(Offset(x0, y0), Offset(x0 + len, y0), lp);
      for (int i = 0; i <= 5; i++) {
        c.drawLine(Offset(x0 + len * i / 5, y0 - 3 * mmPx), Offset(x0 + len * i / 5, y0), lp);
      }
      drawText(c, '50 م', Offset(x0 + len / 2, y0 - 6 * mmPx), 4 * mmPx, pal.text);
    }
  }
}

/// يرسم الورقة إلى PNG بدقة dpi.
Future<Image> renderSheet(Project pr, Pal pal, ImgStore imgs, {double dpi = 150}) async {
  final pg = pr.page;
  final pxPerMm = dpi / 25.4;
  final k = pxPerMm * 1000 / pg.scale; // بكسل لكل متر
  final w = (pg.wMm * pxPerMm).round(), h = (pg.hMm * pxPerMm).round();
  final rec = PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = pal.paper);
  final v = Vp(k, -pg.ox * k, -pg.oy * k);
  final so = SceneOpts(pal, grid: false, paper: true, forExport: true);
  c.clipRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  drawScene(c, Size(w.toDouble(), h.toDouble()), pr, v, so, imgs);
  return rec.endRecording().toImage(w, h);
}
