// كاتب DXF (ASCII, AC1009) — الإحداثيات بالمتر، محور Y للأعلى (نقلب Y الداخلي).
import 'dart:math' as m;
import 'geom.dart';
import 'model.dart';
import 'project.dart';

int _aci(int argb) {
  final r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255;
  const pal = {
    1: [255, 0, 0],
    2: [255, 255, 0],
    3: [0, 255, 0],
    4: [0, 255, 255],
    5: [0, 0, 255],
    6: [255, 0, 255],
    7: [255, 255, 255],
    8: [128, 128, 128],
    9: [192, 192, 192],
  };
  int best = 7;
  double bd = double.infinity;
  pal.forEach((k, v) {
    final d = ((v[0] - r) * (v[0] - r) + (v[1] - g) * (v[1] - g) + (v[2] - b) * (v[2] - b)).toDouble();
    if (d < bd) {
      bd = d;
      best = k;
    }
  });
  return best;
}

String _f(double v) => rd(v).toString();

/// العربية في DXF القديم تُكتب بصيغة \U+XXXX التي يفهمها AutoCAD.
String dxfText(String s) => s.runes.map((r) => r < 128 ? String.fromCharCode(r) : '\\U+${r.toRadixString(16).toUpperCase().padLeft(4, '0')}').join();

String projectToDxf(Project pr) {
  final sb = StringBuffer();
  void g(int c, Object v) => sb
    ..writeln(c)
    ..writeln(v);
  String ln(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_$\-]'), '_');
  final names = <String, String>{};
  for (final l in pr.layers) {
    names[l.name] = ln(l.name);
  }
  String lay(Obj o) => names[o.layer] ?? '0';

  g(0, 'SECTION');
  g(2, 'HEADER');
  g(9, r'$ACADVER');
  g(1, 'AC1009');
  g(9, r'$INSUNITS');
  g(70, 6);
  g(0, 'ENDSEC');
  g(0, 'SECTION');
  g(2, 'TABLES');
  g(0, 'TABLE');
  g(2, 'LAYER');
  g(70, pr.layers.length);
  for (final l in pr.layers) {
    g(0, 'LAYER');
    g(2, names[l.name]!);
    g(70, 0);
    g(62, _aci(l.color));
    g(6, 'CONTINUOUS');
  }
  g(0, 'ENDTAB');
  g(0, 'ENDSEC');
  g(0, 'SECTION');
  g(2, 'ENTITIES');

  void poly(String layer, List<P> pts, bool closed, [int? color]) {
    g(0, 'POLYLINE');
    g(8, layer);
    if (color != null) g(62, _aci(color));
    g(66, 1);
    g(70, closed ? 1 : 0);
    for (final p in pts) {
      g(0, 'VERTEX');
      g(8, layer);
      g(10, _f(p.x));
      g(20, _f(-p.y));
      g(30, 0);
    }
    g(0, 'SEQEND');
    g(8, layer);
  }

  void text(String layer, String s, P p, double h, double rotDeg) {
    g(0, 'TEXT');
    g(8, layer);
    g(10, _f(p.x));
    g(20, _f(-p.y));
    g(30, 0);
    g(40, _f(h));
    g(1, dxfText(s));
    g(50, _f(mod360(-rotDeg)));
    g(72, 1);
    g(11, _f(p.x));
    g(21, _f(-p.y));
    g(31, 0);
  }

  final tH = pr.page.scale * 2.5 / 1000;
  for (final o in pr.objs) {
    if (!pr.live(o) || o is ImageObj) continue;
    final L = lay(o);
    if (o is Plot) {
      poly(L, o.pts, true);
      final c = o.center;
      text(L, o.no, P(c.x, c.y - tH * .7), tH, 0);
      text(L, o.areaText, P(c.x, c.y + tH * .7), tH * .8, 0);
    } else if (o is Road) {
      poly(L, o.pts, o.closed);
      for (final e in o.edges) {
        poly(L, [e.a, e.b], false);
      }
      if (o.name.isNotEmpty && o.pts.length >= 2) {
        final a = o.pts.first, b = o.pts.last, d = b - a;
        text(L, o.name, mid(a, b), o.w * .3, mod360(m2d(d)));
      }
    } else if (o is Line) {
      poly(L, o.pts, o.closed, o.color);
    } else if (o is CircleObj) {
      g(0, 'CIRCLE');
      g(8, L);
      g(10, _f(o.c.x));
      g(20, _f(-o.c.y));
      g(30, 0);
      g(40, _f(o.r));
    } else if (o is Tree) {
      g(0, 'CIRCLE');
      g(8, L);
      g(10, _f(o.c.x));
      g(20, _f(-o.c.y));
      g(30, 0);
      g(40, _f(o.r));
    } else if (o is Dim) {
      final l = o.line;
      poly(L, [o.a, l[0], l[1], o.b], false);
      text(L, fmtNum(o.length), mid(l[0], l[1]), tH, mod360(m2d(o.b - o.a)));
    } else if (o is TextObj) {
      text(L, o.s, o.p, o.fs, o.rot);
    } else if (o is Compass) {
      for (int i = 0; i < 4; i++) {
        poly(L, [o.c, o.tip(i)], false);
        poly(L, o.head(i), true);
        text(L, Compass.names[i], o.labelAt(i), o.fs, 0);
      }
    }
  }
  for (final b in pr.blocks) {
    final h = pr.blockHull(b);
    if (h.length < 3) continue;
    poly(names['SIDEWALK'] ?? '0', offsetConvex(h, b.w), true);
  }
  g(0, 'ENDSEC');
  g(0, 'EOF');
  return sb.toString();
}

double m2d(P d) => m.atan2(d.y, d.x) * r2d;
