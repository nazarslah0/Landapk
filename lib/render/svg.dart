// تصدير SVG متجهي: دقة لا نهائية، يُفتح في المتصفح وInkscape وIllustrator ويمكن تحويله لـ PDF متجهي.
import 'dart:math' as m;
import 'dart:ui' show Color;
import '../core/geom.dart';
import '../core/model.dart';
import '../core/project.dart';
import 'palette.dart';
import 'scene.dart' show readableAngle;
import 'ivory.dart';

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

String _n(double v) {
  var s = v.toStringAsFixed(4);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s == '-0' ? '0' : s;
}

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll("'", '&apos;').replaceAll('"', '&quot;');

String _pts(List<P> p) => p.map((e) => '${_n(e.x)},${_n(e.y)}').join(' ');

String exportSvg(Project pr, Pal pal) {
  final pg = pr.page;
  final mm = pg.scale / 1000; // متر على الأرض لكل 1 مم على الورق
  final u = mm * 25.4 / 160; // متر لكل "بكسل شاشة" (يطابق نسب الشاشة والتصدير النقطي)
  final iv = pr.style == 'ivory' && !pr.printBW;
  final sb = StringBuffer();
  sb.writeln("<?xml version='1.0' encoding='UTF-8'?>");
  sb.writeln("<svg xmlns='http://www.w3.org/2000/svg' width='${_n(pg.wMm)}mm' height='${_n(pg.hMm)}mm' "
      "viewBox='${_n(pg.ox)} ${_n(pg.oy)} ${_n(pg.wM)} ${_n(pg.hM)}' font-family='Tahoma, Arial, Noto Naskh Arabic, sans-serif'>");
  if (iv) {
    sb.writeln("<defs><linearGradient id='pp' x1='0' y1='0' x2='1' y2='1'><stop offset='0' stop-color='#FFFBF0'/><stop offset='.5' stop-color='${_hex(pal.paper)}'/><stop offset='1' stop-color='#F6EEDA'/></linearGradient>"
        "<radialGradient id='tg' cx='.38' cy='.32' r='.8'><stop offset='0' stop-color='#7BC36E'/><stop offset='.55' stop-color='#3E9A47'/><stop offset='1' stop-color='#1F6B2E'/></radialGradient>"
        "<g id='tr'><ellipse cx='.22' cy='.3' rx='1' ry='.9' fill='#000' opacity='.2'/>"
        "${[for (int i = 0; i < 6; i++) "<circle cx='${_n(.6 * m.cos(i * m.pi / 3))}' cy='${_n(.6 * m.sin(i * m.pi / 3))}' r='.5' fill='#2F8A3C'/>"].join()}"
        "<circle r='.86' fill='url(#tg)'/><circle cx='-.28' cy='-.32' r='.3' fill='#9AD68C' opacity='.4'/></g></defs>");
    sb.writeln("<rect x='${_n(pg.ox)}' y='${_n(pg.oy)}' width='${_n(pg.wM)}' height='${_n(pg.hM)}' fill='url(#pp)'/>");
  } else {
    sb.writeln("<rect x='${_n(pg.ox)}' y='${_n(pg.oy)}' width='${_n(pg.wM)}' height='${_n(pg.hM)}' fill='${_hex(pal.paper)}'/>");
  }
  void treeAt(P c, double r) => sb.writeln("<use href='#tr' transform='translate(${_n(c.x)} ${_n(c.y)}) scale(${_n(r)})'/>");

  void text(String s, P at, double size, Color col, {double rotDeg = 0, bool bold = false}) {
    final rot = rotDeg == 0 ? '' : " transform='rotate(${_n(rotDeg)} ${_n(at.x)} ${_n(at.y)})'";
    sb.writeln("<text x='${_n(at.x)}' y='${_n(at.y)}' font-size='${_n(size)}' fill='${_hex(col)}' text-anchor='middle' "
        "dominant-baseline='central' direction='rtl'${bold ? " font-weight='bold'" : ''}$rot>${_esc(s)}</text>");
  }

  final arcs = blockArcs(pr);
  final roads = pr.objs.whereType<Road>().where(pr.live).map((r) => roadForRender(r, arcs)).toList();
  String roadEl(Road r, double w, Color col) {
    final tag = r.closed ? 'polygon' : 'polyline';
    return "<$tag points='${_pts(r.pts)}' fill='none' stroke='${_hex(col)}' stroke-width='${_n(w)}' stroke-linejoin='miter' stroke-miterlimit='4'/>";
  }

  String dashEls(List<List<P>> ds, String col, double w) =>
      ds.map((d) => "<polyline points='${_pts(d)}' fill='none' stroke='$col' stroke-width='${_n(w)}'/>").join();

  void sidewalks() {
    var bi = 0;
    for (final b in pr.blocks) {
      final h = pr.blockHull(b);
      if (h.length < 3) continue;
      final oh = offsetConvex(h, b.w);
      if (!iv) {
        sb.writeln("<polygon points='${_pts(oh)}' fill='${_hex(Color(b.color ?? pal.swF.toARGB32()))}' stroke='${_hex(pal.swB)}' stroke-width='${_n(1.2 * u)}' stroke-linejoin='miter'/>");
        continue;
      }
      final outer = oh;
      final base = Color(b.color ?? pal.swF.toARGB32());
      final mort = _hex(Color.lerp(base, const Color(0xFFFFFFFF), .5)!);
      final id = 'bk${bi++}';
      sb.writeln("<defs><pattern id='$id' patternUnits='userSpaceOnUse' width='${_n(3.6 * mm)}' height='${_n(2.2 * mm)}'>"
          "<rect width='${_n(3.6 * mm)}' height='${_n(2.2 * mm)}' fill='${_hex(base)}'/>"
          "<path d='M0 0H${_n(3.6 * mm)}M0 ${_n(1.1 * mm)}H${_n(3.6 * mm)}M0 0V${_n(1.1 * mm)}M${_n(1.8 * mm)} 0V${_n(1.1 * mm)}M${_n(.9 * mm)} ${_n(1.1 * mm)}V${_n(2.2 * mm)}M${_n(2.7 * mm)} ${_n(1.1 * mm)}V${_n(2.2 * mm)}' stroke='$mort' stroke-width='${_n(.13 * mm)}' fill='none'/>"
          "</pattern></defs>");
      sb.writeln("<path d='M${_pts(outer).replaceAll(' ', 'L')}ZM${_pts(h).replaceAll(' ', 'L')}Z' fill='url(#$id)' fill-rule='evenodd'/>");
      final cw = .55 * mm;
      sb.writeln("<polygon points='${_pts(outer)}' fill='none' stroke='#fff' stroke-width='${_n(cw)}' stroke-linejoin='round'/>");
      sb.writeln(dashEls(dashPolylines(outer, true, 1.5 * mm, 1.5 * mm), _hex(pal.curb), cw));
      sb.writeln("<polygon points='${_pts(h)}' fill='none' stroke='#fff' stroke-width='${_n(.35 * mm)}'/>");
    }
  }

  // اسم الشارع وموضعه (فجوة خط الوسط قبله وبعده)
  RoadLabelSpot? spotOf(Road r, double sz, bool bold) {
    if (!(pr.streetNames && r.showName && r.name.isNotEmpty) || sz < (iv ? 6 : 8) * u) return null;
    return roadLabelSpot(r, estTextW(r.name, sz, bold: bold));
  }

  double lblSize(Road r) => iv ? m.min(r.w * .5, 2.9 * mm) : m.min(r.w * .5, 16 * u);

  if (iv) {
    for (final r in roads) {
      sb.writeln(roadEl(r, r.w, Color(r.color ?? pal.stF.toARGB32())));
    }
    for (final r in roads) {
      if (!r.dots || r.w < 14 * u) continue;
      final sz = lblSize(r);
      final sp = spotOf(r, sz, true);
      sb.writeln(dashEls(dashPolylines(r.pts, r.closed, 2.4 * mm, 1.8 * mm, gapC: sp?.s ?? -1, gapHalf: sp == null ? 0 : estTextW(r.name, sz, bold: true) / 2 + sz * .9), _hex(pal.roadLine), .32 * mm));
    }
    sidewalks();
    for (final r in roads) {
      final sz = lblSize(r);
      final sp = spotOf(r, sz, true);
      if (sp != null) text(r.name, sp.pos, sz, pal.roadLine, rotDeg: readableAngle(sp.dir) * r2d, bold: true);
    }
  } else {
    for (final r in roads) {
      sb.writeln(roadEl(r, r.w + 2.4 * u, pal.stB));
    }
    for (final r in roads) {
      sb.writeln(roadEl(r, r.w, Color(r.color ?? pal.stF.toARGB32())));
    }
    sidewalks(); // فوق الشوارع كي تظهر الأرصفة بين البلوكات
    for (final r in roads) {
      final sz = lblSize(r);
      final sp = spotOf(r, sz, false);
      if (r.dots) {
        sb.writeln(dashEls(dashPolylines(r.pts, r.closed, 8 * u, 8 * u, gapC: sp?.s ?? -1, gapHalf: sp == null ? 0 : estTextW(r.name, sz) / 2 + sz * .9), _hex(pal.stB), u)
            .replaceAll("fill='none'", "fill='none' stroke-opacity='.55'"));
      }
      if (sp != null) text(r.name, sp.pos, sz, pal.text, rotDeg: readableAngle(sp.dir) * r2d);
    }
  }

  // القطع
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    sb.writeln("<polygon points='${_pts(p.pts)}' fill='${_hex(Color(p.fill ?? pal.plotF.toARGB32()))}' stroke='${_hex(Color(p.border ?? pal.plotB.toARGB32()))}' stroke-width='${_n(iv ? m.max(1.4 * u, .26 * mm) : 1.4 * u)}' stroke-linejoin='miter'/>");
  }
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    final b = p.bounds;
    final wpx = b.w / u, hpx = b.h / u;
    final ctr = areaCentroid(p.pts);
    final fs0 = (12.0 * p.fs).clamp(8.0, 22.0);
    final numSz = fs0 * 1.15 * u;
    final tw = p.no.length * numSz * .62, th = numSz * 1.1;
    final r = m.max(tw, th) / 2 + numSz * .32;
    final withCircle = wpx >= 28 && hpx >= 24 && (2 * r / u) < m.min(wpx, hpx) * .9;
    final areaSz = fs0 * .8 * u;
    final areaH = areaSz * 1.1;
    final gap = fs0 * .25 * u;
    final showAreaNow = pr.showArea && hpx > 48 && wpx > 44;
    final blockH = showAreaNow ? 2 * r + gap + areaH : 2 * r;
    final cc = P(ctr.x, ctr.y - blockH / 2 + r);
    if (p.plain) {
      if (pr.showArea && hpx > 28 && wpx > 44) text(p.areaText, ctr, areaSz * 1.15, pal.text);
    } else {
    if (withCircle) {
      sb.writeln("<circle cx='${_n(cc.x)}' cy='${_n(cc.y)}' r='${_n(r)}' fill='none' stroke='${_hex(Color(p.circleColor ?? pal.circle.toARGB32()))}' stroke-width='${_n(1.2 * u)}'/>");
    }
    text(p.no, cc, numSz, pal.text, bold: true);
    if (showAreaNow) text(p.areaText, P(ctr.x, cc.y + r + gap + areaH / 2), areaSz, pal.text);
    }
    {
      final cen = vcenter(p.pts);
      for (int i = 0; i < p.pts.length; i++) {
        final a = p.pts[i], q = p.pts[(i + 1) % p.pts.length];
        if (a.distTo(q) / u < 12) continue;
        final mp = mid(a, q);
        var n = (q - a).unit.perp;
        if (n.dot(mp - cen) < 0) n = -n;
        final str = p.edgeText(i);
        var sz = fs0 * .75 * u * pr.dimScale * (iv ? 1.15 : 1.0);
        final tw = estTextW(str, sz, bold: iv);
        final avail = a.distTo(q) * .92;
        if (tw > avail) {
          sz *= avail / tw;
          if (sz < fs0 * .75 * u * .6) continue;
        }
        final pos = mp - n * (sz * .55 + .5 * u);
        text(str, pos, sz, pal.dim, rotDeg: readableAngle(q - a) * r2d, bold: iv);
      }
    }
  }

  if (iv) {
    for (final t in autoTrees(pr, maxR: 2.0 * mm)) {
      treeAt(t.c, t.r);
    }
  }
  for (final t in pr.objs.whereType<Tree>()) {
    if (pr.live(t)) treeAt(t.c, t.r);
  }

  // خطوط ودوائر وأبعاد ونصوص
  for (final o in pr.objs) {
    if (!pr.live(o)) continue;
    if (o is Line) {
      final tag = o.closed ? 'polygon' : 'polyline';
      sb.writeln("<$tag points='${_pts(o.pts)}' fill='none' stroke='${_hex(Color(o.color ?? pal.text.toARGB32()))}' stroke-width='${_n(o.lw * u)}' stroke-linecap='round'/>");
    } else if (o is CircleObj) {
      sb.writeln("<circle cx='${_n(o.c.x)}' cy='${_n(o.c.y)}' r='${_n(o.r)}' fill='none' stroke='${_hex(Color(o.color ?? pal.circle.toARGB32()))}' stroke-width='${_n(1.4 * u)}'/>");
    } else if (o is Dim) {
      final l = o.line;
      final col = _hex(pal.dim);
      final sw = _n(u);
      sb.writeln("<g stroke='$col' stroke-width='$sw' fill='none'>"
          "<line x1='${_n(o.a.x)}' y1='${_n(o.a.y)}' x2='${_n(l[0].x)}' y2='${_n(l[0].y)}'/>"
          "<line x1='${_n(o.b.x)}' y1='${_n(o.b.y)}' x2='${_n(l[1].x)}' y2='${_n(l[1].y)}'/>"
          "<line x1='${_n(l[0].x)}' y1='${_n(l[0].y)}' x2='${_n(l[1].x)}' y2='${_n(l[1].y)}'/></g>");
      final mp = mid(l[0], l[1]);
      text(fmtNum(o.length), P(mp.x, mp.y - 8 * u * pr.dimScale), 10 * u * pr.dimScale, pal.dim, rotDeg: readableAngle(o.b - o.a) * r2d, bold: iv);
    } else if (o is TextObj) {
      text(o.s, o.p, m.max(7 * u, o.fs), Color(o.color ?? pal.text.toARGB32()), rotDeg: o.rot, bold: o.bold);
    } else if (o is Compass) {
      final colC = Color(o.color ?? pal.text.toARGB32());
      final colH = _hex(colC);
      for (int i = 0; i < 4; i++) {
        final t = o.tip(i);
        sb.writeln("<line x1='${_n(o.c.x)}' y1='${_n(o.c.y)}' x2='${_n(t.x)}' y2='${_n(t.y)}' stroke='$colH' stroke-width='${_n(1.6 * u)}' stroke-linecap='round'/>");
        sb.writeln("<polygon points='${o.head(i).map((q) => '${_n(q.x)},${_n(q.y)}').join(' ')}' fill='$colH'/>");
        text(Compass.names[i], o.labelAt(i), m.max(7 * u, o.fs), colC, bold: true);
      }
    }
  }

  if (iv) {
    sb.writeln("<g transform='translate(${_n(pg.ox)} ${_n(pg.oy)}) scale(${_n(mm)})'>");
    ivoryDecor(_SvgGx(sb), pr, pal, pg.wMm, pg.hMm);
    sb.writeln('</g></svg>');
    return sb.toString();
  }
  // الإطار وجدول العنوان
  final line = _hex(pal.paperLine);
  sb.writeln("<rect x='${_n(pg.ox)}' y='${_n(pg.oy)}' width='${_n(pg.wM)}' height='${_n(pg.hM)}' fill='none' stroke='$line' stroke-width='${_n(1.6 * u)}'/>");
  if (pg.frame) {
    final mg = 10 * mm;
    sb.writeln("<rect x='${_n(pg.ox + mg)}' y='${_n(pg.oy + mg)}' width='${_n(pg.wM - 2 * mg)}' height='${_n(pg.hM - 2 * mg)}' fill='none' stroke='$line' stroke-width='${_n(2.4 * u)}'/>");
    if (pg.titleBlock) {
      final tw = 90 * mm, th = 22 * mm;
      final x = pg.ox + pg.wM - mg - tw, y = pg.oy + pg.hM - mg - th;
      sb.writeln("<rect x='${_n(x)}' y='${_n(y)}' width='${_n(tw)}' height='${_n(th)}' fill='none' stroke='$line' stroke-width='${_n(1.6 * u)}'/>");
      sb.writeln("<line x1='${_n(x)}' y1='${_n(y + th / 2)}' x2='${_n(x + tw)}' y2='${_n(y + th / 2)}' stroke='$line' stroke-width='${_n(1.6 * u)}'/>");
      text(pr.name, P(x + tw / 2, y + th / 4), 5 * mm, pal.text, bold: true);
      text('1:${pg.scale.round()}  •  ${pg.size}', P(x + tw / 2, y + th * .75), 4 * mm, pal.text);
    }
    if (pg.north) {
      final cx = pg.ox + mg + 14 * mm, cy = pg.oy + mg + 16 * mm, h = 12 * mm;
      sb.writeln("<polygon points='${_n(cx)},${_n(cy - h)} ${_n(cx + h * .35)},${_n(cy + h * .6)} ${_n(cx)},${_n(cy + h * .3)} ${_n(cx - h * .35)},${_n(cy + h * .6)}' fill='${_hex(pal.text)}'/>");
      text('N', P(cx, cy - h - 4 * mm), 5 * mm, pal.text, bold: true);
    }
    if (pg.bar) {
      final x0 = pg.ox + mg + 10 * mm, y0 = pg.oy + pg.hM - mg - 8 * mm;
      final sw = _n(2.4 * u);
      sb.writeln("<line x1='${_n(x0)}' y1='${_n(y0)}' x2='${_n(x0 + 50)}' y2='${_n(y0)}' stroke='${_hex(pal.text)}' stroke-width='$sw'/>");
      for (int i = 0; i <= 5; i++) {
        final x = x0 + 50 * i / 5;
        sb.writeln("<line x1='${_n(x)}' y1='${_n(y0 - 3 * mm)}' x2='${_n(x)}' y2='${_n(y0)}' stroke='${_hex(pal.text)}' stroke-width='$sw'/>");
      }
      text('50 م', P(x0 + 25, y0 - 6 * mm), 4 * mm, pal.text);
    }
  }
  sb.writeln('</svg>');
  return sb.toString();
}

class _SvgGx extends Gx {
  final StringBuffer sb;
  _SvgGx(this.sb);
  String _fill(Color? c) => c == null ? "fill='none'" : "fill='${_hex(c)}'${c.a < 1 ? " fill-opacity='${_n(c.a)}'" : ''}";
  String _stroke(Color? c, double sw) => c == null ? '' : " stroke='${_hex(c)}' stroke-width='${_n(sw)}'${c.a < 1 ? " stroke-opacity='${_n(c.a)}'" : ''}";

  @override
  void rrect(double x, double y, double w, double h, double r, {Color? fill, Color? stroke, double sw = .2}) =>
      sb.writeln("<rect x='${_n(x)}' y='${_n(y)}' width='${_n(w)}' height='${_n(h)}' rx='${_n(r)}' ${_fill(fill)}${_stroke(stroke, sw)}/>");

  @override
  void circle(double cx, double cy, double r, {Color? fill, Color? stroke, double sw = .2}) =>
      sb.writeln("<circle cx='${_n(cx)}' cy='${_n(cy)}' r='${_n(r)}' ${_fill(fill)}${_stroke(stroke, sw)}/>");

  @override
  void poly(List<P> pts, {Color? fill, Color? stroke, double sw = .2, bool close = true}) =>
      sb.writeln("<${close ? 'polygon' : 'polyline'} points='${_pts(pts)}' ${_fill(fill)}${_stroke(stroke, sw)} stroke-linejoin='round'/>");

  @override
  void line(double x0, double y0, double x1, double y1, Color col, double sw, {double? dash}) =>
      sb.writeln("<line x1='${_n(x0)}' y1='${_n(y0)}' x2='${_n(x1)}' y2='${_n(y1)}'${_stroke(col, sw)}${dash == null ? '' : " stroke-dasharray='${_n(dash)} ${_n(dash)}'"}/>");

  @override
  void text(String s, double cx, double cy, double size, Color col, {bool bold = false, double rotDeg = 0}) {
    final rot = rotDeg == 0 ? '' : " transform='rotate(${_n(rotDeg)} ${_n(cx)} ${_n(cy)})'";
    sb.writeln("<text x='${_n(cx)}' y='${_n(cy)}' font-size='${_n(size)}' fill='${_hex(col)}' text-anchor='middle' dominant-baseline='central' direction='rtl'${bold ? " font-weight='bold'" : ''}$rot>${_esc(s)}</text>");
  }

  @override
  double textW(String s, double size, {bool bold = false}) => estTextW(s, size, bold: bold);

  @override
  void tree(double cx, double cy, double r) => sb.writeln("<use href='#tr' transform='translate(${_n(cx)} ${_n(cy)}) scale(${_n(r)})'/>");
}
