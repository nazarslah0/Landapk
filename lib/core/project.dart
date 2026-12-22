// المشروع: الطبقات والكائنات والعمليات الهندسية (نقل، تدوير، رصيف، شارع، زوايا...) + التراجع.
import 'dart:convert';
import 'dart:math' as m;
import 'geom.dart';
import 'model.dart';
import 'numbers.dart';

const Map<String, List<double>> kSizes = {
  'A4': [210, 297],
  'A3': [297, 420],
  'A2': [420, 594],
  'A1': [594, 841],
  'A0': [841, 1189],
};

class PageSetup {
  String size = 'A3';
  bool landscape = true;
  double scale = 1000;
  double ox = 0, oy = 0;
  bool frame = true;
  bool titleBlock = false;
  bool north = false;
  bool bar = false;
  bool legend = false; // مفتاح الخريطة (النمط العاجي)

  double get wMm => landscape ? kSizes[size]![1] : kSizes[size]![0];
  double get hMm => landscape ? kSizes[size]![0] : kSizes[size]![1];

  /// أبعاد الورقة بالمتر على الأرض.
  double get wM => wMm * scale / 1000;
  double get hM => hMm * scale / 1000;

  PageSetup clone() => PageSetup()
    ..size = size
    ..landscape = landscape
    ..scale = scale
    ..ox = ox
    ..oy = oy
    ..frame = frame
    ..titleBlock = titleBlock
    ..north = north
    ..bar = bar
    ..legend = legend;

  Map<String, dynamic> toJson() => {'s': size, 'l': landscape, 'sc': scale, 'ox': ox, 'oy': oy, 'fr': frame, 'tb': titleBlock, 'no': north, 'ba': bar, 'lg': legend};
  static PageSetup fromJson(Map<String, dynamic> j) => PageSetup()
    ..size = (j['s'] ?? 'A3') as String
    ..landscape = j['l'] != false
    ..scale = ((j['sc'] ?? 1000) as num).toDouble()
    ..ox = ((j['ox'] ?? 0) as num).toDouble()
    ..oy = ((j['oy'] ?? 0) as num).toDouble()
    ..frame = j['fr'] != false
    ..titleBlock = j['tb'] == true
    ..north = j['no'] == true
    ..bar = j['ba'] == true
    ..legend = j['lg'] == true;
}

class CornerParams {
  String mode; // rect90 | angle | chamfer | fillet
  double val;
  String mv; // vertex | next | prev
  double d;
  double r;
  bool all;
  CornerParams({this.mode = 'rect90', this.val = 90, this.mv = 'vertex', this.d = 1, this.r = 3, this.all = false});
}

class Cluster {
  final List<Plot> plots;
  final double gap;
  Cluster(this.plots, this.gap);
  List<int> get ids => plots.map((p) => p.id).toList();
}

class Project {
  String name = 'مخطط جديد';
  List<Layer> layers = defaultLayers();
  List<Obj> objs = [];
  List<Block> blocks = [];
  PageSetup page = PageSetup();
  int nextId = 1;
  Map<String, int> pal = {};
  bool printBW = false;
  bool streetNames = true;
  bool stickRoad = true;
  bool showArea = true; // إظهار المساحة داخل القطعة
  bool showEdges = true; // إظهار أطوال الأضلاع
  bool showPaper = true;
  /// ربط الأبعاد بالرسم: عند التفعيل تتبع الأرقام المعروضة الأبعاد الفعلية عند التحجيم، وتعدّل الخصائص الأبعاد فعلياً.
  bool linkDims = false;
  /// نمط الإخراج: 'classic' الهندسي الحالي، 'ivory' العاجي (رصيف طابوق + أسفلت + أشجار + لوحة جانبية).
  String style = 'classic';
  bool autoTrees = true; // أشجار تلقائية على الأرصفة (النمط العاجي)
  double treeGap = 30; // المسافة بين الأشجار (م)
  double dimScale = 1.3; // تكبير أرقام الأبعاد عند الإخراج
  Map<String, String> images = {}; // key -> base64
  Map<String, dynamic> snapCfg = {};

  final List<String> _undo = [];
  final List<String> _redo = [];

  static List<Layer> defaultLayers() => [
        Layer('0', 'عام', 0xFF9AA4B2),
        Layer('PLOTS', 'القطع', 0xFF173B5E),
        Layer('ROADS', 'الشوارع', 0xFF667085),
        Layer('SIDEWALK', 'الأرصفة', 0xFF344054),
        Layer('DIMS', 'الأبعاد', 0xFF0E7490),
        Layer('TEXT', 'النصوص', 0xFF202B36),
        Layer('AUX', 'مساعدة', 0xFFB565E0),
        Layer('REF', 'صورة مرجعية', 0xFF8A929E),
      ];

  // ------------------------------------------------------------ بحث
  Layer layerOf(String n) => layers.firstWhere((l) => l.name == n, orElse: () => layers.first);
  Obj? byId(int id) {
    for (final o in objs) {
      if (o.id == id) return o;
    }
    return null;
  }

  Iterable<Plot> get plots => objs.whereType<Plot>();
  bool live(Obj o) => layerOf(o.layer).visible && !o.hidden;

  /// قابل للتعديل (مرئي وغير مقفل).
  bool free(Obj o) => live(o) && !layerOf(o.layer).locked && !o.locked;

  /// قابل للتحديد: الصورة المرجعية لا تُحدَّد أبداً (لها وضع تحرير خاص).
  bool selectable(Obj o) => o is! ImageObj && free(o);

  List<Obj> objsOf(Iterable<int> ids) {
    final s = ids.toSet();
    return objs.where((o) => s.contains(o.id)).toList();
  }

  int newId() => nextId++;

  T add<T extends Obj>(T o) {
    objs.add(o);
    return o;
  }

  String nextNo() {
    int mx = 0;
    for (final p in plots) {
      final v = int.tryParse(toAsciiDigits(p.no));
      if (v != null && v > mx) mx = v;
    }
    return '${mx + 1}';
  }

  Box? contentBounds({bool withImages = true}) {
    Box? b;
    for (final o in objs) {
      if (!live(o)) continue;
      if (!withImages && o is ImageObj) continue;
      b = b == null ? o.bounds : b.union(o.bounds);
    }
    return b;
  }

  // ------------------------------------------------------------ تراجع
  Map<String, dynamic> toJson({bool withImages = true}) {
    final used = <String>{};
    for (final o in objs) {
      if (o is ImageObj) used.add(o.key);
    }
    return {
      'v': 3,
      'name': name,
      'layers': layers.map((e) => e.toJson()).toList(),
      'objs': objs.map((e) => e.toJson()).toList(),
      'blocks': blocks.map((e) => e.toJson()).toList(),
      'page': page.toJson(),
      'next': nextId,
      'pal': pal,
      'snap': snapCfg,
      'opt': {'bw': printBW, 'sn': streetNames, 'st': stickRoad, 'paper': showPaper, 'sa': showArea, 'se': showEdges, 'ld': linkDims, 'sty': style, 'at': autoTrees, 'tg': treeGap, 'ds': dimScale},
      if (withImages) 'images': {for (final k in used) if (images[k] != null) k: images[k]},
    };
  }

  void loadJson(Map<String, dynamic> j) {
    name = (j['name'] ?? 'مخطط') as String;
    layers = (j['layers'] as List? ?? []).map((e) => Layer.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    if (layers.isEmpty) layers = defaultLayers();
    for (final d in defaultLayers()) {
      if (!layers.any((l) => l.name == d.name)) layers.add(d);
    }
    objs = (j['objs'] as List? ?? []).map((e) => Obj.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    blocks = (j['blocks'] as List? ?? []).map((e) => Block.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    page = j['page'] is Map ? PageSetup.fromJson(Map<String, dynamic>.from(j['page'] as Map)) : PageSetup();
    int mx = 0;
    for (final o in objs) {
      if (o.id > mx) mx = o.id;
    }
    nextId = m.max(((j['next'] ?? 1) as num).toInt(), mx + 1);
    pal = {};
    snapCfg = j['snap'] is Map ? Map<String, dynamic>.from(j['snap'] as Map) : {};
    if (j['pal'] is Map) (j['pal'] as Map).forEach((k, v) => pal[k.toString()] = (v as num).toInt());
    final o = j['opt'];
    if (o is Map) {
      printBW = o['bw'] == true;
      streetNames = o['sn'] != false;
      stickRoad = o['st'] != false;
      showPaper = o['paper'] != false;
      showArea = o['sa'] != false;
      showEdges = o['se'] != false;
      linkDims = o['ld'] == true;
      style = o['sty'] == 'ivory' ? 'ivory' : 'classic';
      autoTrees = o['at'] != false;
      treeGap = ((o['tg'] ?? 30) as num).toDouble().clamp(8.0, 200.0).toDouble();
      dimScale = ((o['ds'] ?? 1.3) as num).toDouble().clamp(0.8, 3.0).toDouble();
    }
    if (j['images'] is Map) (j['images'] as Map).forEach((k, v) => images[k.toString()] = v.toString());
  }

  String encode({bool withImages = true}) => jsonEncode(toJson(withImages: withImages));

  /// حالة خفيفة للتراجع (بلا الصور).
  String _snap() => jsonEncode(toJson(withImages: false));

  void pushUndo() {
    _undo.add(_snap());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void _restore(String s) {
    final keep = Map<String, String>.from(images);
    final j = jsonDecode(s) as Map<String, dynamic>;
    final keepName = name; // اسم المشروع ليس جزءاً من التراجع
    loadJson(j);
    name = keepName;
    images = keep;
  }

  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(_snap());
    _restore(_undo.removeLast());
    return true;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_snap());
    _restore(_redo.removeLast());
    return true;
  }

  void clearHistory() {
    _undo.clear();
    _redo.clear();
  }

  // ------------------------------------------------------------ تحويلات
  Box? boundsOfIds(Iterable<int> ids) {
    Box? b;
    for (final o in objsOf(ids)) {
      b = b == null ? o.bounds : b.union(o.bounds);
    }
    return b;
  }

  List<Obj> _editable(Iterable<int> ids) => objsOf(ids).where(free).toList();

  void transform(Iterable<int> ids, Xf t) {
    for (final o in _editable(ids)) {
      o.apply(t);
    }
  }

  void move(Iterable<int> ids, double dx, double dy) => transform(ids, Xf.move(dx, dy));

  /// تدوير 90° عكس عقارب الساعة حول مركز المحدد.
  void rotate90(Iterable<int> ids, {bool ccw = true}) {
    final l = _editable(ids);
    if (l.isEmpty) return;
    Box? b;
    for (final o in l) {
      b = b == null ? o.bounds : b.union(o.bounds);
    }
    transform(l.map((e) => e.id), Xf.rotate(ccw ? -90 : 90, b!.center));
  }

  void rotateBy(Iterable<int> ids, double deg, P c) => transform(ids, Xf.rotate(deg, c));

  void scaleAbout(Iterable<int> ids, double k, P c) {
    final l = _editable(ids);
    for (final o in l) {
      if (o is Plot) o.clearLabels();
    }
    transform(l.map((e) => e.id), Xf.scale(k, c));
    final s = ids.toSet();
    for (final b in blocks) {
      if (b.ids.isNotEmpty && b.ids.every(s.contains)) b.w = rd(b.w * k);
    }
  }

  /// محاذاة العناصر إلى إطار المجموعة: left/right/top/bottom/hcenter/vcenter.
  void alignObjs(Iterable<int> ids, String mode) {
    final l = _editable(ids).where((o) => o is! ImageObj).toList();
    if (l.length < 2) return;
    Box? u;
    for (final o in l) {
      u = u == null ? o.bounds : u.union(o.bounds);
    }
    for (final o in l) {
      final b = o.bounds;
      double dx = 0, dy = 0;
      switch (mode) {
        case 'left':
          dx = u!.x0 - b.x0;
          break;
        case 'right':
          dx = u!.x1 - b.x1;
          break;
        case 'top':
          dy = u!.y0 - b.y0;
          break;
        case 'bottom':
          dy = u!.y1 - b.y1;
          break;
        case 'hcenter':
          dy = u!.center.y - b.center.y;
          break;
        case 'vcenter':
          dx = u!.center.x - b.center.x;
          break;
      }
      if (dx != 0 || dy != 0) o.apply(Xf.move(dx, dy));
    }
  }

  /// توزيع متساوٍ للمسافات بين العناصر أفقياً (h=true) أو رأسياً.
  void distributeObjs(Iterable<int> ids, {required bool horizontal}) {
    final l = _editable(ids).where((o) => o is! ImageObj).toList();
    if (l.length < 3) return;
    l.sort((a, b) => horizontal ? a.bounds.x0.compareTo(b.bounds.x0) : a.bounds.y0.compareTo(b.bounds.y0));
    final first = l.first.bounds, last = l.last.bounds;
    double total = 0;
    for (final o in l) {
      total += horizontal ? o.bounds.w : o.bounds.h;
    }
    final span = horizontal ? last.x1 - first.x0 : last.y1 - first.y0;
    final gap = (span - total) / (l.length - 1);
    double cur = horizontal ? first.x1 : first.y1;
    for (int i = 1; i < l.length - 1; i++) {
      final b = l[i].bounds;
      final target = cur + gap;
      final d = horizontal ? target - b.x0 : target - b.y0;
      l[i].apply(horizontal ? Xf.move(d, 0) : Xf.move(0, d));
      cur = target + (horizontal ? b.w : b.h);
    }
  }

  void mirrorVertical(Iterable<int> ids) {
    final l = _editable(ids);
    if (l.isEmpty) return;
    Box? b;
    for (final o in l) {
      b = b == null ? o.bounds : b.union(o.bounds);
    }
    final c = b!.center;
    transform(l.map((e) => e.id), Xf.mirror(c, P(c.x, c.y + 1)));
  }

  void mirrorHorizontal(Iterable<int> ids) {
    final l = _editable(ids);
    if (l.isEmpty) return;
    Box? b;
    for (final o in l) {
      b = b == null ? o.bounds : b.union(o.bounds);
    }
    final c = b!.center;
    transform(l.map((e) => e.id), Xf.mirror(c, P(c.x + 1, c.y)));
  }

  List<int> copy(Iterable<int> ids, double dx, double dy) {
    final out = <int>[];
    final map = <int, int>{};
    for (final o in _editable(ids)) {
      if (o is ImageObj) continue;
      final q = o.clone()..id = newId();
      if (q is Plot && RegExp(r'^\d+$').hasMatch(toAsciiDigits(q.no))) q.no = formatLike(int.parse(nextNo()), q.no);
      q.apply(Xf.move(dx, dy));
      objs.add(q);
      map[o.id] = q.id;
      out.add(q.id);
    }
    // انسخ الأرصفة للبلوكات المنسوخة بالكامل
    for (final b in List<Block>.from(blocks)) {
      if (b.ids.isNotEmpty && b.ids.every(map.containsKey)) {
        blocks.add(Block(b.ids.map((e) => map[e]!).toList(), b.w, color: b.color));
      }
    }
    return out;
  }

  void delete(Iterable<int> ids) {
    final s = _editable(ids).map((e) => e.id).toSet();
    objs.removeWhere((o) => s.contains(o.id));
    for (final b in blocks) {
      b.ids.removeWhere(s.contains);
    }
    blocks.removeWhere((b) => b.ids.isEmpty);
  }

  /// استبدال قطعة بقطع جديدة (تقسيم) مع بقائها في رصيف البلوك نفسه.
  List<Plot> splitPlot(int id, List<Plot> Function() make) {
    Block? block;
    for (final b in blocks) {
      if (b.ids.contains(id)) block = b;
    }
    delete([id]);
    final out = make();
    if (block != null) {
      block.ids.addAll(out.map((e) => e.id));
      if (!blocks.contains(block)) blocks.add(block);
    }
    return out;
  }

  // ------------------------------------------------------------ إنشاء
  Plot addPlot(List<P> pts, {String? no}) {
    final p = Plot(newId(), 'PLOTS', pts, no: no ?? nextNo());
    objs.add(p);
    return p;
  }

  /// شبكة قطع مستطيلة: rows×cols بحجم w×h، تبدأ من origin (الزاوية العليا اليسرى).
  List<Plot> addGrid(P origin, int rows, int cols, double w, double h, {int startNo = 0, double rotDeg = 0}) {
    int n = startNo > 0 ? startNo : int.parse(nextNo());
    final out = <Plot>[];
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final x = origin.x + c * w, y = origin.y + r * h;
        var pts = [P(x, y), P(x + w, y), P(x + w, y + h), P(x, y + h)];
        if (rotDeg != 0) pts = pts.map((e) => e.rotated(rotDeg, origin)).toList();
        out.add(addPlot(pts, no: '${n++}'));
      }
    }
    return out;
  }

  /// قطعة مستطيلة بالأبعاد: الزاوية العليا اليسرى [o]، العرض [w] (أفقي) والطول [l] (رأسي).
  Plot addPlotSized(P o, double w, double l, {String? no}) {
    return addPlot([P(o.x, o.y), P(o.x + w, o.y), P(o.x + w, o.y + l), P(o.x, o.y + l)], no: no);
  }

  Plot addRect(P a, P b) {
    final x0 = m.min(a.x, b.x), x1 = m.max(a.x, b.x), y0 = m.min(a.y, b.y), y1 = m.max(a.y, b.y);
    return addPlot([P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1)]);
  }

  Road addRoad(List<P> pts, double w, {String name = '', bool closed = false}) {
    final r = Road(newId(), 'ROADS', pts, w)
      ..name = name
      ..closed = closed;
    objs.add(r);
    return r;
  }

  Line addLine(List<P> pts, {bool closed = false}) {
    final l = Line(newId(), '0', pts)..closed = closed;
    objs.add(l);
    return l;
  }

  TextObj addText(String s, P p, {double fs = 1}) {
    final t = TextObj(newId(), 'TEXT', s, p)..fs = fs;
    objs.add(t);
    return t;
  }

  Compass addCompass(P c, double len, double fs) {
    final k = Compass(newId(), 'TEXT', c, len, fs);
    objs.add(k);
    return k;
  }

  Tree addTree(P c, double r) {
    final t = Tree(newId(), 'TEXT', c, r);
    objs.add(t);
    return t;
  }

  Dim addDim(P a, P b, double off) {
    final d = Dim(newId(), 'DIMS', a, b, off);
    objs.add(d);
    return d;
  }

  void autoDimensions(Iterable<int> ids, double off) {
    for (final o in objsOf(ids)) {
      if (o is! Plot || !free(o)) continue;
      for (int i = 0; i < o.pts.length; i++) {
        final a = o.pts[i], b = o.pts[(i + 1) % o.pts.length];
        if (a.distTo(b) < 0.5) continue;
        addDim(a, b, off);
      }
    }
  }

  /// قبل تعديل شكل قطعة: مع ربط الأبعاد تتبع الأرقام الشكل الجديد، وبدونه تُثبَّت الأرقام الحالية.
  void fixLabels(Plot p) {
    if (linkDims) {
      p.clearLabels();
    } else {
      p.freezeLabels();
    }
  }

  // ------------------------------------------------------------ تحرير رؤوس القطعة
  /// تحريك رأس قطعة (يثبّت الأرقام المعروضة أولاً).
  void movePlotVertex(Plot p, int i, P to) {
    fixLabels(p);
    p.pts = List<P>.from(p.pts)..[i] = to;
  }

  void insertPlotVertex(Plot p, int afterIdx, P at) {
    fixLabels(p);
    final l = List<P>.from(p.pts)..insert(afterIdx + 1, at);
    p.pts = l;
    p.shiftLabelsInsert(afterIdx);
  }

  bool removePlotVertex(Plot p, int i) {
    if (p.pts.length <= 3) return false;
    fixLabels(p);
    p.pts = List<P>.from(p.pts)..removeAt(i);
    p.shiftLabelsRemove(i);
    return true;
  }

  // ------------------------------------------------------------ الأرصفة والبلوكات
  List<P> plotCorners(Iterable<int> ids) {
    final s = ids.toSet();
    final t = <P>[];
    for (final p in plots) {
      if (s.contains(p.id)) t.addAll(p.pts);
    }
    return t;
  }

  List<P> blockHull(Block b) {
    final t = plotCorners(b.ids);
    return t.length >= 3 ? convexHull(t) : <P>[];
  }

  Block? blockOf(Iterable<int> ids) {
    final s = ids.toSet();
    for (final b in blocks) {
      if (b.ids.any(s.contains)) return b;
    }
    return null;
  }

  Block addSidewalk(Iterable<int> ids, double w, {int? color}) {
    final s = ids.toSet();
    for (final b in blocks) {
      b.ids.removeWhere(s.contains);
    }
    blocks.removeWhere((b) => b.ids.isEmpty);
    final b = Block(s.toList(), w, color: color);
    blocks.add(b);
    return b;
  }

  void removeSidewalk(Iterable<int> ids) {
    final s = ids.toSet();
    blocks.removeWhere((b) => b.ids.any(s.contains));
  }

  /// تجميع القطع إلى بلوكات (قطع متلاصقة).
  List<Cluster> clusters(Iterable<int> ids) {
    final pl = objsOf(ids).whereType<Plot>().toList();
    final par = List<int>.generate(pl.length, (i) => i);
    int f(int i) {
      while (par[i] != i) {
        par[i] = par[par[i]];
        i = par[i];
      }
      return i;
    }

    const tol = .6;
    final bb = pl.map((p) => p.bounds).toList();
    bool near(Plot a, Plot b) {
      bool t(List<P> x, List<P> y) {
        for (final v in x) {
          for (int j = 0; j < y.length; j++) {
            if (nearestOnSeg(v, y[j], y[(j + 1) % y.length]).d < tol) return true;
          }
        }
        return false;
      }

      return t(a.pts, b.pts) || t(b.pts, a.pts);
    }

    for (int i = 0; i < pl.length; i++) {
      for (int j = i + 1; j < pl.length; j++) {
        if (!bb[i].inflate(tol).hits(bb[j])) continue;
        if (near(pl[i], pl[j])) par[f(i)] = f(j);
      }
    }
    final g = <int, List<Plot>>{};
    for (int i = 0; i < pl.length; i++) {
      g.putIfAbsent(f(i), () => []).add(pl[i]);
    }
    return g.values.map((l) {
      final b = blockOf(l.map((e) => e.id));
      return Cluster(l, b?.w ?? 0);
    }).toList();
  }

  // ------------------------------------------------------------ الشوارع
  /// مسافة الفاصل (عرض الرصيف) لمجموعة قطع.
  double gapFor(Iterable<int> ids) => blockOf(ids)?.w ?? 0;

  int hullEdgeAt(List<P> h, P p) {
    int bi = 0;
    double bd = double.infinity;
    for (int i = 0; i < h.length; i++) {
      final d = nearestOnSeg(p, h[i], h[(i + 1) % h.length]).d;
      if (d < bd) {
        bd = d;
        bi = i;
      }
    }
    return bi;
  }

  /// شارع على جهة واحدة من البلوك، ملاصق لحافة الرصيف.
  Res<Road> roadOnSide(Iterable<int> ids, int edge, double w, double gap, {double ext = 0, String name = ''}) {
    final h = convexHull(plotCorners(ids));
    if (h.length < 3) return const Res.fail('حدد قطعتين على الأقل');
    final a = h[edge % h.length], b = h[(edge + 1) % h.length];
    final u = (b - a).unit, c0 = vcenter(h);
    var nn = u.perp;
    if (nn.dot(a - c0) < 0) nn = -nn;
    final dd = gap + w / 2;
    final p1 = a + nn * dd - u * ext, p2 = b + nn * dd + u * ext;
    return Res.ok(addRoad([P(rd(p1.x), rd(p1.y)), P(rd(p2.x), rd(p2.y))], w, name: name));
  }

  /// شارع حول مجموعة قطع (حلقة مغلقة) مع شوارع بين البلوكات وضبط المسافة.
  /// يعيد رسالة تنبيه اختيارية في err إن نجح جزئياً.
  Res<List<Road>> roadAround(Iterable<int> ids, double w, double gap,
      {double cornerR = 0, bool middle = true, bool adjust = true, String name = ''}) {
    final idList = ids.toList();
    final cls = clusters(idList);
    final out = <Road>[];
    String? note;
    if (cls.length > 1 && (middle || adjust)) {
      final br = _betweenStreets(cls, w, adjust, middle);
      if (br == null) {
        note = 'ترتيب البلوكات غير منتظم — أُنشئت الحلقة الخارجية فقط';
      } else {
        out.addAll(br);
      }
    }
    final h = convexHull(plotCorners(idList));
    if (h.length < 3) return const Res.fail('حدد قطعتين على الأقل');
    var pts = offsetConvex(h, gap + w / 2);
    if (cornerR > 0) {
      final f = filletPoly(pts, cornerR);
      if (!f.ok) return Res.fail(f.err!);
      pts = f.v!;
    }
    final ring = addRoad(pts.map((e) => P(rd(e.x), rd(e.y))).toList(), w, name: name, closed: true);
    // شوارع الوسط تمتد حتى الحلقة
    final ext = gap + w / 2;
    for (final r in out) {
      final dir = (r.pts[1] - r.pts[0]).unit;
      r.pts = [r.pts[0] - dir * ext, r.pts[1] + dir * ext];
      r.name = name;
    }
    lastNote = note;
    return Res.ok(<Road>[ring, ...out]);
  }

  String? lastNote;

  List<Road>? _betweenStreets(List<Cluster> cls, double w, bool adjust, bool wantRoad) {
    final th = cls.first.plots.first.pts.length >= 2 ? _mainAngle(cls.first.plots.first) : 0.0;
    final U = P(1, 0).rotated(th), N = P(0, 1).rotated(th);
    ({double u0, double u1, double n0, double n1}) ext(Cluster c) {
      double u0 = double.infinity, u1 = -double.infinity, n0 = double.infinity, n1 = -double.infinity;
      for (final p in c.plots) {
        for (final q in p.pts) {
          final u = q.dot(U), n = q.dot(N);
          u0 = m.min(u0, u);
          u1 = m.max(u1, u);
          n0 = m.min(n0, n);
          n1 = m.max(n1, n);
        }
      }
      return (u0: u0, u1: u1, n0: n0, n1: n1);
    }

    var ex = cls.map(ext).toList();
    double ovl(double a0, double a1, double b0, double b1) => m.min(a1, b1) - m.max(a0, b0);
    List<int>? stacked(bool alongN) {
      final o = List<int>.generate(cls.length, (i) => i)
        ..sort((i, j) => alongN ? ex[i].n0.compareTo(ex[j].n0) : ex[i].u0.compareTo(ex[j].u0));
      for (int k = 1; k < o.length; k++) {
        final a = ex[o[k - 1]], b = ex[o[k]];
        final ov = alongN ? ovl(a.u0, a.u1, b.u0, b.u1) : ovl(a.n0, a.n1, b.n0, b.n1);
        if (ov <= 0) return null;
      }
      return o;
    }

    var alongN = true;
    var ord = stacked(true);
    if (ord == null) {
      ord = stacked(false);
      alongN = false;
    }
    if (ord == null) return null;
    final D = alongN ? N : U, O = alongN ? U : N;
    for (int k = 1; k < ord.length; k++) {
      ex = cls.map(ext).toList();
      final a = ex[ord[k - 1]], b = ex[ord[k]];
      final free0 = alongN ? b.n0 - a.n1 : b.u0 - a.u1;
      final avail = free0 - cls[ord[k - 1]].gap - cls[ord[k]].gap;
      final delta = adjust ? w - avail : 0.0;
      if (delta.abs() > 1e-6) {
        for (int j = k; j < ord.length; j++) {
          for (final p in cls[ord[j]].plots) {
            p.apply(Xf.move(D.x * delta, D.y * delta));
          }
        }
      }
    }
    ex = cls.map(ext).toList();
    final lo = ex.map((e) => alongN ? e.u0 : e.n0).reduce(m.min), hi = ex.map((e) => alongN ? e.u1 : e.n1).reduce(m.max);
    final roads = <Road>[];
    if (wantRoad) {
      for (int k = 1; k < ord.length; k++) {
        final a = ex[ord[k - 1]];
        final c = (alongN ? a.n1 : a.u1) + cls[ord[k - 1]].gap + w / 2;
        final p0 = D * c + O * lo, p1 = D * c + O * hi;
        roads.add(addRoad([P(rd(p0.x), rd(p0.y)), P(rd(p1.x), rd(p1.y))], w));
      }
    }
    return roads;
  }

  double _mainAngle(Plot p) {
    // اتجاه أطول ضلع للقطعة الأولى (لتحديد محاور الصف/العمود).
    double best = 0, bl = -1;
    for (int i = 0; i < p.pts.length; i++) {
      final l = p.edgeLen(i);
      if (l > bl) {
        bl = l;
        final d = p.pts[(i + 1) % p.pts.length] - p.pts[i];
        best = m.atan2(d.y, d.x) * r2d;
      }
    }
    // نُطبّع إلى [-45,45] ليكون المحور الأفقي الأقرب
    double a = best % 90;
    if (a > 45) a -= 90;
    if (a < -45) a += 90;
    return a;
  }

  // ------------------------------------------------------------ الالتصاق
  List<EdgeN> sidewalkEdges(Block b) {
    final h = blockHull(b);
    if (h.length < 3) return [];
    final oh = offsetConvex(h, b.w), c = vcenter(h), out = <EdgeN>[];
    for (int i = 0; i < oh.length; i++) {
      final a = oh[i], bb = oh[(i + 1) % oh.length];
      var n = (bb - a).unit.perp;
      if (n.dot(mid(a, bb) - c) < 0) n = -n;
      out.add(EdgeN(a, bb, n));
    }
    return out;
  }

  /// بعد تحريك مجموعة: ألصِق رصيف البلوك بحافة شارع قريب (أو العكس). يعيد true إن التصق.
  bool stickMoved(Set<int> moved, double tol) {
    if (!stickRoad || moved.isEmpty) return false;
    final mB = blocks.where((b) => b.ids.isNotEmpty && b.ids.every(moved.contains)).toList();
    final sB = blocks.where((b) => !b.ids.any(moved.contains)).toList();
    final mR = objs.whereType<Road>().where((r) => moved.contains(r.id)).toList();
    final sR = objs.whereType<Road>().where((r) => live(r) && !moved.contains(r.id)).toList();
    List<EdgeN> sw(List<Block> l) => l.expand(sidewalkEdges).toList();
    List<EdgeN> rd2(List<Road> l) => l.expand((r) => r.edges).toList();
    final pairs = [
      [sw(mB), rd2(sR)],
      [rd2(mR), sw(sB)],
    ];
    double? bestD;
    P? bestN;
    for (final pr in pairs) {
      for (final a in pr[0]) {
        for (final b in pr[1]) {
          if (a.n.dot(b.n) > -.98) continue;
          final ub = (b.b - b.a).unit;
          final d = (a.a - b.a).dot(b.n);
          if (d.abs() > tol) continue;
          final pa = (a.a - b.a).dot(ub), pb = (a.b - b.a).dot(ub), lb = b.a.distTo(b.b);
          final ov = m.min(m.max(pa, pb), lb) - m.max(m.min(pa, pb), 0);
          if (ov < m.min(.5, lb * .2)) continue;
          if (bestD == null || d.abs() < bestD.abs()) {
            bestD = d;
            bestN = b.n;
          }
        }
      }
    }
    if (bestD == null || bestN == null || bestD.abs() < 1e-4) return false;
    move(moved, -bestD * bestN.x, -bestD * bestN.y);
    return true;
  }

  // ------------------------------------------------------------ الزوايا
  Res<List<P>> cornerCalc(List<P> pts, int i, CornerParams cp) {
    switch (cp.mode) {
      case 'chamfer':
        return chamferPoly(pts, i, cp.d);
      case 'fillet':
        return filletPoly(pts, cp.r, idx: cp.all ? null : [i]);
      case 'angle':
        return setCornerAngle(pts, i, cp.val, cp.mv);
      default:
        return setCornerAngle(pts, i, 90, cp.mv);
    }
  }

  void applyPoints(Plot p, List<P> pts) {
    p.pts = pts.map((e) => P(rd(e.x), rd(e.y))).toList();
    p.clearLabels();
  }

  // ------------------------------------------------------------ الصورة
  ImageObj? addImage(String key, String b64, double aspect, P center, double widthM, String name) {
    images[key] = b64;
    final o = ImageObj(newId(), 'REF', key, center, widthM, widthM / aspect)..name = name;
    objs.add(o);
    return o;
  }

  /// معايرة: نقطتان على الصورة ومسافتهما الحقيقية.
  Res<double> calibrate(ImageObj img, P a, P b, double real) {
    final d = a.distTo(b);
    if (d < 1e-6) return const Res.fail('النقطتان متطابقتان');
    if (!(real > 0)) return const Res.fail('أدخل مسافة صحيحة أكبر من صفر');
    final k = real / d;
    img.apply(Xf.scale(k, a));
    return Res.ok(k);
  }
}
