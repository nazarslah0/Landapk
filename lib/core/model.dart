// النموذج: الكائنات والتحويلات. كل الكائنات قابلة للنسخ العميق والتسلسل JSON.
import 'dart:math' as m;
import 'geom.dart';
import 'numbers.dart';

/// تحويل تآلفي: x' = a*x + c*y + tx ، y' = b*x + d*y + ty
class Xf {
  final double a, b, c, d, tx, ty;
  const Xf(this.a, this.b, this.c, this.d, this.tx, this.ty);
  static const Xf identity = Xf(1, 0, 0, 1, 0, 0);

  factory Xf.move(double dx, double dy) => Xf(1, 0, 0, 1, dx, dy);

  factory Xf.rotate(double deg, P c) {
    final r = deg * d2r, cs = m.cos(r), sn = m.sin(r);
    return Xf(cs, sn, -sn, cs, c.x - cs * c.x + sn * c.y, c.y - sn * c.x - cs * c.y);
  }

  factory Xf.scale(double k, P c) => Xf(k, 0, 0, k, c.x * (1 - k), c.y * (1 - k));

  /// انعكاس حول المستقيم المار بالنقطتين p1,p2.
  factory Xf.mirror(P p1, P p2) {
    final u = (p2 - p1).unit;
    final a = 2 * u.x * u.x - 1, c = 2 * u.x * u.y, d = 2 * u.y * u.y - 1;
    return Xf(a, c, c, d, p1.x - (a * p1.x + c * p1.y), p1.y - (c * p1.x + d * p1.y));
  }

  P apply(P p) => P(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty);
  double get det => a * d - b * c;
  double get scaleFactor => m.sqrt(det.abs());
  bool get mirrored => det < 0;
  double get angleDeg => m.atan2(b, a) * r2d;
}

class Layer {
  String name;
  String ar;
  int color;
  bool visible;
  bool locked;
  Layer(this.name, this.ar, this.color, {this.visible = true, this.locked = false});
  Layer clone() => Layer(name, ar, color, visible: visible, locked: locked);
  Map<String, dynamic> toJson() => {'n': name, 'ar': ar, 'c': color, 'v': visible, 'l': locked};
  factory Layer.fromJson(Map<String, dynamic> j) => Layer(j['n'] as String, (j['ar'] ?? j['n']) as String, (j['c'] as num).toInt(),
      visible: j['v'] != false, locked: j['l'] == true);
}

class Block {
  List<int> ids;
  double w;
  int? color;
  Block(this.ids, this.w, {this.color});
  Block clone() => Block(List<int>.from(ids), w, color: color);
  Map<String, dynamic> toJson() => {'ids': ids, 'w': w, if (color != null) 'c': color};
  factory Block.fromJson(Map<String, dynamic> j) =>
      Block((j['ids'] as List).map((e) => (e as num).toInt()).toList(), (j['w'] as num).toDouble(), color: (j['c'] as num?)?.toInt());
}

abstract class Obj {
  int id;
  String layer;
  bool hidden = false;
  bool locked = false;
  Obj(this.id, this.layer);

  String get kind;
  List<P> get verts;
  Box get bounds => boundsOf(verts);
  Obj clone();
  void apply(Xf t);
  bool hit(P p, double tol);

  /// قطع مستقيمة للالتقاط (أزواج نقاط).
  List<List<P>> get segs;

  Map<String, dynamic> toJson();

  void _base(Map<String, dynamic> j) {
    j['k'] = kind;
    j['id'] = id;
    j['ly'] = layer;
    if (hidden) j['hid'] = true;
    if (locked) j['lk'] = true;
  }

  static Obj fromJson(Map<String, dynamic> j) {
    final id = (j['id'] as num).toInt();
    final ly = (j['ly'] ?? '0') as String;
    Obj o;
    switch (j['k']) {
      case 'plot':
        o = Plot(id, ly, _pts(j['pts']), no: (j['no'] ?? '').toString())
          ..lab = _strMap(j['lab'])
          ..fill = (j['fill'] as num?)?.toInt()
          ..border = (j['bd'] as num?)?.toInt()
          ..circleColor = (j['cc'] as num?)?.toInt()
          ..plain = j['pl'] == true
          ..fs = ((j['fs'] ?? 1) as num).toDouble();
        break;
      case 'road':
        o = Road(id, ly, _pts(j['pts']), ((j['w'] ?? 10) as num).toDouble())
          ..closed = j['closed'] == true
          ..name = (j['name'] ?? '') as String
          ..color = (j['c'] as num?)?.toInt()
          ..showName = j['sn'] != false
          ..dots = j['dots'] != false;
        break;
      case 'line':
        o = Line(id, ly, _pts(j['pts']))
          ..closed = j['closed'] == true
          ..color = (j['c'] as num?)?.toInt()
          ..lw = ((j['lw'] ?? 1.5) as num).toDouble();
        break;
      case 'circle':
        o = CircleObj(id, ly, P.fromJson(j['c']), (j['r'] as num).toDouble())..color = (j['col'] as num?)?.toInt();
        break;
      case 'dim':
        o = Dim(id, ly, P.fromJson(j['a']), P.fromJson(j['b']), ((j['off'] ?? 2) as num).toDouble());
        break;
      case 'text':
        o = TextObj(id, ly, (j['s'] ?? '') as String, P.fromJson(j['p']))
          ..fs = ((j['fs'] ?? 1) as num).toDouble()
          ..rot = ((j['rot'] ?? 0) as num).toDouble()
          ..color = (j['c'] as num?)?.toInt()
          ..bold = j['b'] == true;
        break;
      case 'compass':
        o = Compass(id, ly, P.fromJson(j['c']), ((j['len'] ?? 20) as num).toDouble(), ((j['fs'] ?? 3) as num).toDouble())
          ..rot = ((j['rot'] ?? 0) as num).toDouble()
          ..color = (j['col'] as num?)?.toInt();
        break;
      case 'tree':
        o = Tree(id, ly, P.fromJson(j['c']), ((j['r'] ?? 2.5) as num).toDouble());
        break;
      case 'img':
        o = ImageObj(id, ly, (j['key'] ?? '') as String, P.fromJson(j['c']), (j['w'] as num).toDouble(), (j['h'] as num).toDouble())
          ..rot = ((j['rot'] ?? 0) as num).toDouble()
          ..flip = j['fl'] == true
          ..opacity = ((j['op'] ?? .6) as num).toDouble()
          ..name = (j['nm'] ?? '') as String;
        break;
      default:
        throw FormatException('نوع كائن غير معروف: ${j['k']}');
    }
    o.hidden = j['hid'] == true;
    o.locked = j['lk'] == true;
    return o;
  }
}

List<P> _pts(dynamic l) => (l as List).map((e) => P.fromJson(e)).toList();
Map<String, String> _strMap(dynamic j) {
  final r = <String, String>{};
  if (j is Map) j.forEach((k, v) => r[k.toString()] = v.toString());
  return r;
}

List<List<P>> _segsOf(List<P> p, bool closed) {
  final out = <List<P>>[];
  final n = closed ? p.length : p.length - 1;
  for (int i = 0; i < n; i++) {
    out.add([p[i], p[(i + 1) % p.length]]);
  }
  return out;
}

class Plot extends Obj {
  List<P> pts;
  String no;
  Map<String, String> lab = {};
  int? fill;
  int? border;
  int? circleColor;
  double fs = 1;
  /// أرض مضلعة: بلا دائرة ورقم داخلها (تُعرض المساحة والأطوال فقط).
  bool plain = false;
  Plot(super.id, super.layer, this.pts, {this.no = ''});
  @override
  String get kind => 'plot';
  @override
  List<P> get verts => pts;
  double get area => polyArea(pts);
  P get center => vcenter(pts);
  double edgeLen(int i) => pts[i].distTo(pts[(i + 1) % pts.length]);
  /// اسم الضلع حسب موضعه على الشاشة (للرباعي) أو رقمه.
  String sideName(int i) {
    final n = pts.length;
    if (n != 4) return 'الضلع ${i + 1}';
    final q = pts[i], r = pts[(i + 1) % n], ctr = center;
    final dx = (q.x + r.x) / 2 - ctr.x, dy = (q.y + r.y) / 2 - ctr.y;
    if (dy.abs() >= dx.abs()) return dy < 0 ? 'العلوي' : 'السفلي';
    return dx > 0 ? 'الأيمن' : 'الأيسر';
  }

  String edgeText(int i) => lab['e$i'] ?? '${fmtNum(edgeLen(i))}م';
  String get areaText => lab['a'] ?? '${fmtNum(area)}م²';

  /// الرقم المعتمد للمساحة (المعروض على المخطط إن كان مثبّتاً).
  double get shownArea {
    final s = lab['a'];
    if (s != null) {
      final v = double.tryParse(toAsciiDigits(s).replaceAll('٫', '.').replaceAll(RegExp(r'[^0-9.\-]'), ''));
      if (v != null) return v;
    }
    return area;
  }

  /// تثبيت الأرقام المعروضة قبل تعديل الشكل.
  void freezeLabels() {
    lab.putIfAbsent('a', () => '${fmtNum(area)}م²');
    for (int i = 0; i < pts.length; i++) {
      lab.putIfAbsent('e$i', () => '${fmtNum(edgeLen(i))}م');
    }
  }

  void clearLabels() => lab.clear();

  /// أُضيف رأس بعد الضلع i: أزِح تسميات الأضلاع التالية وألغِ تسمية الضلع المقسوم.
  void shiftLabelsInsert(int i) {
    final old = Map<String, String>.from(lab);
    lab.removeWhere((k, v) => RegExp(r'^e\d+$').hasMatch(k));
    old.forEach((k, v) {
      final mm = RegExp(r'^e(\d+)$').firstMatch(k);
      if (mm == null) return;
      final j = int.parse(mm.group(1)!);
      if (j == i) return;
      lab['e${j > i ? j + 1 : j}'] = v;
    });
  }

  void shiftLabelsRemove(int i) {
    final n = pts.length + 1; // العدد قبل الحذف
    final old = Map<String, String>.from(lab);
    lab.removeWhere((k, v) => RegExp(r'^e\d+$').hasMatch(k));
    old.forEach((k, v) {
      final mm = RegExp(r'^e(\d+)$').firstMatch(k);
      if (mm == null) return;
      final j = int.parse(mm.group(1)!);
      if (j == i || j == (i - 1 + n) % n) return;
      lab['e${j > i ? j - 1 : j}'] = v;
    });
  }

  @override
  Plot clone() => Plot(id, layer, List<P>.from(pts), no: no)
    ..lab = Map<String, String>.from(lab)
    ..fill = fill
    ..border = border
    ..circleColor = circleColor
    ..fs = fs
    ..plain = plain
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    pts = pts.map(t.apply).toList();
  }

  @override
  bool hit(P p, double tol) => pointInPoly(p, pts);
  @override
  List<List<P>> get segs => _segsOf(pts, true);
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['pts'] = pts.map((e) => e.toJson()).toList();
    j['no'] = no;
    if (lab.isNotEmpty) j['lab'] = lab;
    if (fill != null) j['fill'] = fill;
    if (border != null) j['bd'] = border;
    if (circleColor != null) j['cc'] = circleColor;
    if (fs != 1) j['fs'] = fs;
    if (plain) j['pl'] = true;
    return j;
  }
}

class Road extends Obj {
  List<P> pts;
  double w;
  bool closed = false;
  String name = '';
  int? color;
  bool showName = true;
  bool dots = true;
  Road(super.id, super.layer, this.pts, this.w);
  @override
  String get kind => 'road';
  @override
  List<P> get verts => pts;
  @override
  Box get bounds => boundsOf(pts).inflate(w / 2);
  @override
  Road clone() => Road(id, layer, List<P>.from(pts), w)
    ..closed = closed
    ..name = name
    ..color = color
    ..showName = showName
    ..dots = dots
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    pts = pts.map(t.apply).toList();
    w *= t.scaleFactor;
  }

  @override
  List<List<P>> get segs => _segsOf(pts, closed);
  @override
  bool hit(P p, double tol) {
    for (final s in segs) {
      if (nearestOnSeg(p, s[0], s[1]).d <= m.max(w / 2, tol)) return true;
    }
    return false;
  }

  /// حافتا الشارع الطويلتان (للالتصاق): نقاط a,b والاتجاه الخارجي n.
  List<EdgeN> get edges {
    final o = <EdgeN>[];
    for (final s in segs) {
      if (s[0].distTo(s[1]) < 1e-6) continue;
      final n = (s[1] - s[0]).unit.perp;
      for (final sg in [1.0, -1.0]) {
        o.add(EdgeN(s[0] + n * (sg * w / 2), s[1] + n * (sg * w / 2), n * sg));
      }
    }
    return o;
  }

  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['pts'] = pts.map((e) => e.toJson()).toList();
    j['w'] = rd(w);
    if (closed) j['closed'] = true;
    if (name.isNotEmpty) j['name'] = name;
    if (color != null) j['c'] = color;
    if (!showName) j['sn'] = false;
    if (!dots) j['dots'] = false;
    return j;
  }
}

/// حافة موجّهة مع اتجاهها الخارجي.
class EdgeN {
  final P a, b, n;
  const EdgeN(this.a, this.b, this.n);
}

class Line extends Obj {
  List<P> pts;
  bool closed = false;
  int? color;
  double lw = 1.5;
  Line(super.id, super.layer, this.pts);
  @override
  String get kind => 'line';
  @override
  List<P> get verts => pts;
  @override
  Line clone() => Line(id, layer, List<P>.from(pts))
    ..closed = closed
    ..color = color
    ..lw = lw
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) => pts = pts.map(t.apply).toList();
  @override
  List<List<P>> get segs => _segsOf(pts, closed);
  @override
  bool hit(P p, double tol) {
    for (final s in segs) {
      if (nearestOnSeg(p, s[0], s[1]).d <= tol) return true;
    }
    return false;
  }

  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['pts'] = pts.map((e) => e.toJson()).toList();
    if (closed) j['closed'] = true;
    if (color != null) j['c'] = color;
    j['lw'] = lw;
    return j;
  }
}

class CircleObj extends Obj {
  P c;
  double r;
  int? color;
  CircleObj(super.id, super.layer, this.c, this.r);
  @override
  String get kind => 'circle';
  @override
  List<P> get verts => [c, P(c.x + r, c.y), P(c.x, c.y + r), P(c.x - r, c.y), P(c.x, c.y - r)];
  @override
  Box get bounds => Box(c.x - r, c.y - r, c.x + r, c.y + r);
  @override
  CircleObj clone() => CircleObj(id, layer, c, r)
    ..color = color
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    c = t.apply(c);
    r *= t.scaleFactor;
  }

  @override
  List<List<P>> get segs => const [];
  @override
  bool hit(P p, double tol) => (p.distTo(c) - r).abs() <= tol;
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['c'] = c.toJson();
    j['r'] = rd(r);
    if (color != null) j['col'] = color;
    return j;
  }
}

class Dim extends Obj {
  P a, b;
  double off;
  Dim(super.id, super.layer, this.a, this.b, this.off);
  @override
  String get kind => 'dim';
  @override
  List<P> get verts => [a, b];
  double get length => a.distTo(b);
  /// نقطتا خط البعد بعد الإزاحة.
  List<P> get line {
    final n = (b - a).unit.perp * off;
    return [a + n, b + n];
  }

  @override
  Dim clone() => Dim(id, layer, a, b, off)
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    a = t.apply(a);
    b = t.apply(b);
    off *= t.scaleFactor * (t.mirrored ? -1 : 1);
  }

  @override
  List<List<P>> get segs => const [];
  @override
  bool hit(P p, double tol) {
    final l = line;
    return nearestOnSeg(p, l[0], l[1]).d <= tol;
  }

  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['a'] = a.toJson();
    j['b'] = b.toJson();
    j['off'] = rd(off);
    return j;
  }
}

class TextObj extends Obj {
  String s;
  P p;
  double fs = 1;
  double rot = 0;
  int? color;
  bool bold = false;
  TextObj(super.id, super.layer, this.s, this.p);
  @override
  String get kind => 'text';
  @override
  List<P> get verts => [p];
  @override
  Box get bounds => Box(p.x - fs * s.length * .3, p.y - fs, p.x + fs * s.length * .3, p.y + fs);
  @override
  TextObj clone() => TextObj(id, layer, s, p)
    ..fs = fs
    ..rot = rot
    ..color = color
    ..bold = bold
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    p = t.apply(p);
    fs *= t.scaleFactor;
    rot = mod360(rot + (t.mirrored ? -t.angleDeg : t.angleDeg));
  }

  @override
  List<List<P>> get segs => const [];
  @override
  bool hit(P q, double tol) => bounds.inflate(tol).hits(Box(q.x, q.y, q.x, q.y));
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['s'] = s;
    j['p'] = p.toJson();
    j['fs'] = rd(fs);
    if (rot != 0) j['rot'] = rd(rot);
    if (color != null) j['c'] = color;
    if (bold) j['b'] = true;
    return j;
  }
}

/// سهام الاتجاهات الأربعة (شمال/شرق/جنوب/غرب) كعنصر واحد: الطول وحجم الكتابة والدوران قابلة للتعديل.
class Compass extends Obj {
  P c;
  double len; // طول كل سهم (م)
  double fs; // حجم الكتابة (م)
  double rot = 0; // الدوران (°) مع عقارب الساعة
  int? color;
  Compass(super.id, super.layer, this.c, this.len, this.fs);
  static const names = ['شمال', 'شرق', 'جنوب', 'غرب'];
  static const _dirs = [P(0, -1), P(1, 0), P(0, 1), P(-1, 0)];
  @override
  String get kind => 'compass';
  P dir(int i) => _dirs[i].rotated(rot);
  P tip(int i) {
    final d = dir(i);
    return P(c.x + d.x * len, c.y + d.y * len);
  }

  /// مركز الكتابة عند رأس السهم (تبقى الكتابة أفقية مقروءة).
  P labelAt(int i) {
    final d = dir(i);
    final off = fs * (.9 + d.x.abs() * names[i].length * .28);
    return P(c.x + d.x * (len + off), c.y + d.y * (len + off));
  }

  /// مثلث رأس السهم: [الرأس، قاعدة1، قاعدة2].
  List<P> head(int i) {
    final d = dir(i);
    final hl = len * .2, hw = len * .08;
    final bx = c.x + d.x * (len - hl), by = c.y + d.y * (len - hl);
    return [tip(i), P(bx - d.y * hw, by + d.x * hw), P(bx + d.y * hw, by - d.x * hw)];
  }

  @override
  List<P> get verts => [c, for (int i = 0; i < 4; i++) tip(i)];
  @override
  Box get bounds {
    final pts = <P>[c];
    for (int i = 0; i < 4; i++) {
      pts.add(tip(i));
      pts.add(labelAt(i));
    }
    return boundsOf(pts).inflate(fs * 1.1);
  }

  @override
  Compass clone() => Compass(id, layer, c, len, fs)
    ..rot = rot
    ..color = color
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    c = t.apply(c);
    len *= t.scaleFactor;
    fs *= t.scaleFactor;
    rot = mod360(rot + (t.mirrored ? -t.angleDeg : t.angleDeg));
  }

  @override
  List<List<P>> get segs => const [];
  @override
  bool hit(P q, double tol) => bounds.inflate(tol).hits(Box(q.x, q.y, q.x, q.y));
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['c'] = c.toJson();
    j['len'] = rd(len);
    j['fs'] = rd(fs);
    if (rot != 0) j['rot'] = rd(rot);
    if (color != null) j['col'] = color;
    return j;
  }
}

/// شجرة يدوية (تظهر في نمط الإخراج العاجي؛ في النمط الهندسي دائرة خضراء بسيطة).
class Tree extends Obj {
  P c;
  double r; // نصف قطر التاج (م)
  Tree(super.id, super.layer, this.c, this.r);
  @override
  String get kind => 'tree';
  @override
  List<P> get verts => [c];
  @override
  Box get bounds => Box(c.x - r, c.y - r, c.x + r, c.y + r);
  @override
  Tree clone() => Tree(id, layer, c, r)
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    c = t.apply(c);
    r *= t.scaleFactor;
  }

  @override
  List<List<P>> get segs => const [];
  @override
  bool hit(P q, double tol) => q.distTo(c) <= r + tol;
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['c'] = c.toJson();
    j['r'] = rd(r);
    return j;
  }
}

class ImageObj extends Obj {
  String key;
  P c;
  double w, h;
  double rot = 0;
  bool flip = false;
  double opacity = .6;
  String name = '';
  ImageObj(super.id, super.layer, this.key, this.c, this.w, this.h);
  @override
  String get kind => 'img';
  List<P> get corners {
    const f = [P(-1, -1), P(1, -1), P(1, 1), P(-1, 1)];
    return f.map((q) => P(q.x * w / 2, q.y * h / 2).rotated(rot) + c).toList();
  }

  @override
  List<P> get verts => corners;
  @override
  ImageObj clone() => ImageObj(id, layer, key, c, w, h)
    ..rot = rot
    ..flip = flip
    ..opacity = opacity
    ..name = name
    ..hidden = hidden
    ..locked = locked;
  @override
  void apply(Xf t) {
    c = t.apply(c);
    final k = t.scaleFactor;
    w *= k;
    h *= k;
    if (t.mirrored) {
      flip = !flip;
      rot = mod360(-rot + 2 * t.angleDeg);
    } else {
      rot = mod360(rot + t.angleDeg);
    }
  }

  @override
  List<List<P>> get segs => _segsOf(corners, true);
  @override
  bool hit(P p, double tol) => pointInPoly(p, corners);
  @override
  Map<String, dynamic> toJson() {
    final j = <String, dynamic>{};
    _base(j);
    j['key'] = key;
    j['c'] = c.toJson();
    j['w'] = rd(w);
    j['h'] = rd(h);
    if (rot != 0) j['rot'] = rd(rot);
    if (flip) j['fl'] = true;
    j['op'] = opacity;
    j['nm'] = name;
    return j;
  }
}
