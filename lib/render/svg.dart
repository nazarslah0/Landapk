// تصدير SVG متجهي: دقة لا نهائية، يُفتح في المتصفح وInkscape وIllustrator ويمكن تحويله لـ PDF متجهي.
import 'dart:math' as m;
import 'dart:ui' show Color;
import '../core/geom.dart';
import '../core/model.dart';
import '../core/project.dart';
import 'palette.dart';
import 'scene.dart' show readableAngle;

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
  final sb = StringBuffer();
  sb.writeln("<?xml version='1.0' encoding='UTF-8'?>");
  sb.writeln("<svg xmlns='http://www.w3.org/2000/svg' width='${_n(pg.wMm)}mm' height='${_n(pg.hMm)}mm' "
      "viewBox='${_n(pg.ox)} ${_n(pg.oy)} ${_n(pg.wM)} ${_n(pg.hM)}' font-family='Tahoma, Arial, Noto Naskh Arabic, sans-serif'>");
  sb.writeln("<rect x='${_n(pg.ox)}' y='${_n(pg.oy)}' width='${_n(pg.wM)}' height='${_n(pg.hM)}' fill='${_hex(pal.paper)}'/>");

  void text(String s, P at, double size, Color col, {double rotDeg = 0, bool bold = false}) {
    final rot = rotDeg == 0 ? '' : " transform='rotate(${_n(rotDeg)} ${_n(at.x)} ${_n(at.y)})'";
    sb.writeln("<text x='${_n(at.x)}' y='${_n(at.y)}' font-size='${_n(size)}' fill='${_hex(col)}' text-anchor='middle' "
        "dominant-baseline='central' direction='rtl'${bold ? " font-weight='bold'" : ''}$rot>${_esc(s)}</text>");
  }

  // الأرصفة
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    final oh = offsetConvex(h, b.w);
    sb.writeln("<polygon points='${_pts(oh)}' fill='${_hex(Color(b.color ?? pal.swF.toARGB32()))}' stroke='${_hex(pal.swB)}' stroke-width='${_n(1.2 * u)}' stroke-linejoin='miter'/>");
  }

  // الشوارع
  final roads = pr.objs.whereType<Road>().where(pr.live).toList();
  String roadEl(Road r, double w, Color col) {
    final tag = r.closed ? 'polygon' : 'polyline';
    return "<$tag points='${_pts(r.pts)}' fill='none' stroke='${_hex(col)}' stroke-width='${_n(w)}' stroke-linejoin='miter' stroke-miterlimit='4'/>";
  }

  for (final r in roads) {
    sb.writeln(roadEl(r, r.w + 2.4 * u, pal.stB));
  }
  for (final r in roads) {
    sb.writeln(roadEl(r, r.w, Color(r.color ?? pal.stF.toARGB32())));
  }
  for (final r in roads) {
    if (r.dots) {
      final tag = r.closed ? 'polygon' : 'polyline';
      sb.writeln("<$tag points='${_pts(r.pts)}' fill='none' stroke='${_hex(pal.stB)}' stroke-opacity='.55' stroke-width='${_n(u)}' stroke-dasharray='${_n(8 * u)} ${_n(8 * u)}'/>");
    }
    if (pr.streetNames && r.showName && r.name.isNotEmpty) {
      P? best;
      P? bd;
      double bl = 0;
      for (final s in r.segs) {
        final l = s[0].distTo(s[1]);
        if (l > bl) {
          bl = l;
          best = mid(s[0], s[1]);
          bd = s[1] - s[0];
        }
      }
      final sz = m.min(r.w * .5, 16 * u);
      if (best != null && bd != null && sz >= 8 * u) {
        text(r.name, best, sz, pal.text, rotDeg: readableAngle(bd) * r2d);
      }
    }
  }

  // القطع
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    sb.writeln("<polygon points='${_pts(p.pts)}' fill='${_hex(Color(p.fill ?? pal.plotF.toARGB32()))}' stroke='${_hex(Color(p.border ?? pal.plotB.toARGB32()))}' stroke-width='${_n(1.4 * u)}' stroke-linejoin='miter'/>");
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
        final pos = mp - n * (fs0 * .40 * u + .5 * u);
        text(p.edgeText(i), pos, fs0 * .75 * u, pal.dim, rotDeg: readableAngle(q - a) * r2d);
      }
    }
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
      text(fmtNum(o.length), P(mp.x, mp.y - 8 * u), 10 * u, pal.dim, rotDeg: readableAngle(o.b - o.a) * r2d);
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
