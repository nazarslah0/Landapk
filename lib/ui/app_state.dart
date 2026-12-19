// حالة التطبيق: المشروع والعرض والأدوات والتحديد. وكل العمليات القابلة للتراجع.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as m;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../core/blockfill.dart';
import '../core/geo.dart';
import '../core/geom.dart';
import '../core/legacy.dart';
import '../core/gapstreets.dart';
import '../core/model.dart';
import '../core/osm.dart';
import '../core/project.dart';
import '../core/roadtrace.dart';
import '../core/snap.dart';
import '../core/snap_engine.dart';
import '../core/stats.dart';
import '../render/aerial.dart';
import '../render/export.dart';
import '../render/palette.dart';
import '../render/roadscan.dart';
import '../render/scene.dart';
import 'dialogs.dart';
import 'io_service.dart';
import 'osm_service.dart';

typedef AskFn = Future<Map<String, dynamic>?> Function(String title, List<Fld> fields);
enum ImgDrag { none, move, corner }

const kToolNames = {
  'select': 'تحديد',
  'box': 'تحديد بإطار',
  'rect': 'قطعة مستطيلة',
  'poly': 'قطعة متعددة الأضلاع',
  'road': 'شارع',
  'line': 'خط',
  'circle': 'دائرة',
  'dim': 'بُعد',
  'text': 'نص',
  'measure': 'قياس',
  'calibrate': 'معايرة الصورة',
  'side': 'شارع على جهة',
  'corner': 'تعديل زاوية',
  'fill': 'تعبئة بلوك',
  'scan': 'استخراج الشوارع',
};

class AppState extends ChangeNotifier {
  Project pr = Project();
  Vp vp = Vp(3, 0, 0);
  ui.Size canvas = ui.Size.zero;
  final ImgStore imgs = ImgStore();
  final AerialStore aerial = AerialStore();
  Timer? _aTimer;
  AppState() {
    aerial.onUpdate = () {
      if (_aTimer?.isActive ?? false) return;
      _aTimer = Timer(const Duration(milliseconds: 120), notifyListeners);
    };
    aerial.onError = (msg) => say(msg);
  }
  Set<int> sel = {};
  String tool = 'select';
  List<P> draft = [];
  P? cursor;
  P? snapMark;
  String snapKind = 'none';
  bool dark = false;
  bool multi = false;
  final SnapSettings snapS = SnapSettings();
  SnapKind snapK = SnapKind.none;
  String? toast;
  int? imgEdit;
  AskFn? ask;
  String saveState = 'ok';
  Box? boxSel; // مستطيل التحديد (عالمي)

  // لوحة الإزاحة
  bool padOn = true;
  double padStep = .5;
  ui.Offset? padPos;

  Timer? _saveT, _toastT;
  bool _ready = false;
  bool get ready => _ready;

  // ---------------------------------------------------------------- تهيئة
  Future<void> init() async {
    final s = await IoService.readAuto();
    if (s != null) {
      try {
        pr = importProject(s);
        snapS.loadJson(pr.snapCfg);
        pr.clearHistory();
      } catch (_) {}
    }
    await imgs.ensure(pr);
    _ready = true;
    notifyListeners();
  }

  Pal get pal {
    final base = pr.printBW ? Pal.bw : (dark ? Pal.dark : Pal.light);
    return base.withOverrides(pr.pal);
  }

  Pal get exportPal => (pr.printBW ? Pal.bw : Pal.light).withOverrides(pr.pal);

  void say(String s) {
    toast = s;
    _toastT?.cancel();
    _toastT = Timer(const Duration(seconds: 3), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void refresh() => notifyListeners();

  void togglePad() {
    padOn = !padOn;
    notifyListeners();
  }

  void changed() {
    pr.snapCfg = snapS.toJson();
    saveState = 'wait';
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 800), () async {
      try {
        await IoService.writeAuto(pr.encode());
        saveState = 'ok';
      } catch (_) {
        saveState = 'fail';
      }
      notifyListeners();
    });
    // أزِل من التحديد ما لم يعد موجوداً
    sel = sel.where((id) => pr.byId(id) != null).toSet();
    notifyListeners();
  }

  /// نفّذ تعديلاً قابلاً للتراجع.
  void edit(void Function() fn) {
    pr.pushUndo();
    fn();
    changed();
  }

  void undo() {
    if (pr.undo()) {
      draft = [];
      imgs.ensure(pr);
      changed();
    }
  }

  void redo() {
    if (pr.redo()) changed();
  }

  // ---------------------------------------------------------------- العرض
  void setCanvas(ui.Size s) {
    final first = canvas == ui.Size.zero;
    canvas = s;
    if (first && s != ui.Size.zero) fitPaper();
  }

  void fitBox(Box b, {double pad = 24}) {
    if (canvas == ui.Size.zero) return;
    final w = m.max(b.w, 1e-3), h = m.max(b.h, 1e-3);
    final k = m.min((canvas.width - pad * 2) / w, (canvas.height - pad * 2) / h);
    vp.k = k;
    vp.ox = canvas.width / 2 - b.center.x * k;
    vp.oy = canvas.height / 2 - b.center.y * k;
    notifyListeners();
  }

  void fitPaper() {
    final pg = pr.page;
    fitBox(Box(pg.ox, pg.oy, pg.ox + pg.wM, pg.oy + pg.hM));
  }

  void fitContent() {
    final b = pr.contentBounds(withImages: true);
    b == null ? fitPaper() : fitBox(b);
  }

  void zoomAt(ui.Offset f, double factor) {
    final nk = (vp.k * factor).clamp(.02, 4000.0);
    final f2 = nk / vp.k;
    vp.ox = f.dx - (f.dx - vp.ox) * f2;
    vp.oy = f.dy - (f.dy - vp.oy) * f2;
    vp.k = nk;
    notifyListeners();
  }

  void panBy(ui.Offset d) {
    vp.ox += d.dx;
    vp.oy += d.dy;
    notifyListeners();
  }

  double get tolWorld => 14 / vp.k;

  // ---------------------------------------------------------------- أدوات
  void setTool(String t) {
    if (t == tool && t != 'select') t = 'select'; // الضغط على الأداة النشطة يعيد للتحديد
    tool = t;
    draft = [];
    cursor = null;
    snapMark = null;
    boxSel = null;
    if (t != 'select') imgEdit = null;
    if (t != 'scan') _scanRaster = null;
    if (t == 'side') say('اضغط قرب جهة البلوك المحدد');
    if (t == 'corner') say('اضغط قرب زاوية القطعة');
    notifyListeners();
  }

  void cancelDraft() {
    draft = [];
    cursor = null;
    notifyListeners();
  }

  SnapRes snapAt(ui.Offset s, {bool useFrom = true}) {
    final raw = vp.s2w(s);
    final eng = SnapEngine.build(pr, snapS, vp.k, {});
    final r = eng.snapPointAt(raw, from: useFrom && draft.isNotEmpty ? draft.last : null);
    snapMark = r.kind == SnapKind.none || r.kind == SnapKind.grid ? null : r.mark;
    snapK = r.kind;
    return SnapRes(raw + r.t, r.kind.name);
  }

  P _r(P p) => P(rd(p.x), rd(p.y));

  // ---------------------------------------------------------------- النقر
  Future<void> onTap(ui.Offset s) async {
    if (imgEdit != null) return;
    switch (tool) {
      case 'fill':
        _fillAt(vp.s2w(s));
        break;
      case 'scan':
        await _scanAt(vp.s2w(s));
        break;
      case 'select':
      case 'box': {
        if (_hitScaleHandle(s)) break;
        _tapSelect(vp.s2w(s));
        break;
      }
      case 'rect':
      case 'circle':
      case 'dim':
      case 'measure':
      case 'calibrate': {
        final p = _r(snapAt(s).p);
        draft = [...draft, p];
        if (draft.length == 2) await _finish2();
        notifyListeners();
        break;
      }
      case 'poly':
      case 'road':
      case 'line': {
        final p = _r(snapAt(s).p);
        if (draft.length >= 3 && tool != 'road' && p.distTo(draft.first) < tolWorld) {
          await finishDraft();
          return;
        }
        draft = [...draft, p];
        notifyListeners();
        break;
      }
      case 'text': {
        final p = _r(snapAt(s, useFrom: false).p);
        final v = await ask?.call('نص جديد', [const Fld.text('s', 'النص'), Fld.num('fs', 'الحجم (م)', pr.page.scale * 2.5 / 1000)]);
        if (v != null && (v['s'] as String).trim().isNotEmpty) {
          edit(() => sel = {pr.addText((v['s'] as String).trim(), p, fs: v['fs'] as double).id});
        }
        break;
      }
      case 'side': {
        await _tapSide(vp.s2w(s));
        break;
      }
      case 'corner': {
        await _tapCorner(vp.s2w(s));
        break;
      }
    }
  }

  void _tapSelect(P w) {
    final o = pickAt(pr, w, tolWorld);
    if (o == null) {
      if (!multi) sel = {};
    } else if (multi) {
      sel = sel.contains(o.id) ? (sel.toSet()..remove(o.id)) : (sel.toSet()..add(o.id));
    } else {
      sel = {o.id};
      // اختيار قطعة ضمن بلوك بنقرة مزدوجة يتم عبر "تحديد البلوك"
    }
    notifyListeners();
  }

  void selectBlockOfSel() {
    final b = pr.blockOf(sel);
    if (b == null) {
      // البلوك = القطع المتلاصقة
      final cl = pr.clusters(sel);
      sel = {for (final c in cl) ...c.ids};
    } else {
      sel = {...sel, ...b.ids};
    }
    notifyListeners();
  }

  void selectAll() {
    sel = {for (final o in pr.objs) if (pr.selectable(o)) o.id};
    notifyListeners();
  }

  void clearSel() {
    sel = {};
    imgEdit = null;
    notifyListeners();
  }

  Future<void> _finish2() async {
    final a = draft[0], b = draft[1];
    switch (tool) {
      case 'rect': {
        if ((a.x - b.x).abs() < 1e-6 || (a.y - b.y).abs() < 1e-6) {
          draft = [];
          return;
        }
        edit(() => sel = {pr.addRect(a, b).id});
        draft = [];
        break;
      }
      case 'circle': {
        final r = a.distTo(b);
        if (r > 1e-6) edit(() => sel = {pr.add(CircleObj(pr.newId(), '0', a, rd(r))).id});
        draft = [];
        break;
      }
      case 'dim': {
        final off = pr.page.scale * 4 / 1000;
        edit(() => sel = {pr.addDim(a, b, off).id});
        draft = [];
        break;
      }
      case 'measure': {
        final d = b - a;
        say('المسافة ${fmtNum(a.distTo(b))} م   (Δx ${fmtNum(d.x.abs())} • Δy ${fmtNum(d.y.abs())})');
        draft = [];
        break;
      }
      case 'calibrate': {
        final img = pr.objs.whereType<ImageObj>().where(pr.live).firstOrNull;
        if (img == null) {
          say('لا توجد صورة مرجعية');
          draft = [];
          break;
        }
        final v = await ask?.call('معايرة', [Fld.num('d', 'المسافة الحقيقية بين النقطتين (م)', a.distTo(b))]);
        draft = [];
        if (v != null) {
          final dist = v['d'] as double;
          pr.pushUndo();
          final r = pr.calibrate(img, a, b, dist);
          r.ok ? say('تمت المعايرة ×${fmtNum(r.v!, 3)}') : say(r.err!);
          changed();
        }
        break;
      }
    }
  }

  Future<void> finishDraft() async {
    if (draft.length < 2) return;
    switch (tool) {
      case 'poly': {
        if (draft.length < 3) return;
        edit(() {
          final p = pr.addPlot(draft, no: '')..plain = true; // أرض مضلعة: بلا دائرة ورقم
          sel = {p.id};
        });
        break;
      }
      case 'line': {
        final pts = draft;
        edit(() => sel = {pr.addLine(pts).id});
        break;
      }
      case 'road': {
        final pts = draft;
        final v = await ask?.call('خصائص الشارع', [
          const Fld.num('w', 'العرض (م)', 12),
          const Fld.text('n', 'الاسم (اختياري)'),
        ]);
        if (v == null) return;
        edit(() => sel = {pr.addRoad(pts, v['w'] as double, name: v['n'] as String).id});
        break;
      }
    }
    draft = [];
    notifyListeners();
  }

  void undoDraftPoint() {
    if (draft.isNotEmpty) {
      draft = draft.sublist(0, draft.length - 1);
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------- سحب المحدد
  P? _dragLast;
  bool _dragMoved = false;
  int? vertPlot;
  int vertIdx = -1;

  /// هل الضغط على عنصر محدد يمكن سحبه؟ يعيد نوع السحب.
  String dragKind(ui.Offset s) {
    if (imgEdit != null) return 'img';
    if ((tool != 'select' && tool != 'box') || sel.isEmpty) return 'pan';
    final sh = scaleHandles(pr, sel, vp);
    if (sh != null) {
      final hi = sh.hit(s);
      if (hi != null) {
        _scaleCorner = hi;
        return hi == 6 ? 'rotate' : 'scale';
      }
    }
    final w = vp.s2w(s);
    if (sel.length == 1) {
      final o = pr.byId(sel.first);
      if (o is Plot && pr.free(o)) {
        for (int i = 0; i < o.pts.length; i++) {
          if ((vp.w2s(o.pts[i]) - s).distance < 20) {
            vertPlot = o.id;
            vertIdx = i;
            return 'vertex';
          }
        }
      }
    }
    for (final id in sel) {
      final o = pr.byId(id);
      if (o != null && pr.free(o) && o.hit(w, tolWorld)) return 'move';
    }
    return 'pan';
  }

  // حالة سحب المجموعة: نحتفظ بالأصل ونحسب الموضع من الأصل + الإزاحة الخام + إزاحة الالتقاط
  Map<int, Obj> _orig = {};
  SnapEngine? _eng;
  Features? _f0;
  P? _startW;
  SnapResult? _lastSnap;
  bool _snappedEnd = false;

  int _scaleCorner = 0;
  P? _scaleAnchor;
  double _scaleStart = 1;
  P _grabW = const P(0, 0);
  Map<Block, double> _blk0 = {};

  bool _hitScaleHandle(ui.Offset s) {
    if (sel.isEmpty) return false;
    final sh = scaleHandles(pr, sel, vp);
    if (sh == null) return false;
    return sh.hit(s) != null;
  }

  void dragBegin(String kind, ui.Offset s) {
    _dragLast = vp.s2w(s);
    _startW = _dragLast;
    _dragMoved = false;
    _lastSnap = null;
    _snappedEnd = false;
    if (kind == 'img') imgDragBegin(s);
    if (kind == 'move') {
      final ids = sel.where((id) => pr.byId(id) != null && pr.free(pr.byId(id)!)).toSet();
      _orig = {for (final id in ids) id: pr.byId(id)!.clone()};
      _f0 = SnapEngine.featuresOf(pr, ids);
      _eng = SnapEngine.build(pr, snapS, vp.k, ids);
    } else if (kind == 'scale' || kind == 'rotate') {
      final sh = scaleHandles(pr, sel, vp);
      if (sh != null) {
        final ids = sel.where((id) {
          final o = pr.byId(id);
          return o != null && o is! ImageObj && pr.free(o);
        }).toSet();
        _orig = {for (final id in ids) id: pr.byId(id)!.clone()};
        // تثبيت الأطوال والمساحة المعروضة كي لا تتغير مع التحجيم
        for (final o in _orig.values) {
          if (o is Plot) o.freezeLabels();
        }
        final c0 = sh.corners[0], c2 = sh.corners[2];
        _grabW = vp.s2w(s);
        if (kind == 'rotate') {
          _scaleAnchor = P((c0.x + c2.x) / 2, (c0.y + c2.y) / 2);
          _scaleStart = 1;
        } else if (_scaleCorner < 4) {
          _scaleAnchor = sh.corners[(_scaleCorner + 2) % 4];
          _scaleStart = m.max(_grabW.distTo(_scaleAnchor!), 1e-6);
        } else if (_scaleCorner == 4 || _scaleCorner == 7) {
          // العرض فقط: المرساة هي الحافة المقابلة (يسار للمقبض الأيمن، يمين للأيسر)
          _scaleAnchor = P(_scaleCorner == 4 ? c0.x : c2.x, (c0.y + c2.y) / 2);
          final d = _grabW.x - _scaleAnchor!.x;
          _scaleStart = d.abs() < 1e-6 ? 1e-6 : d;
        } else {
          // الطول فقط: المرساة هي الحافة المقابلة (أعلى للمقبض السفلي، أسفل للعلوي)
          _scaleAnchor = P((c0.x + c2.x) / 2, _scaleCorner == 5 ? c0.y : c2.y);
          final d = _grabW.y - _scaleAnchor!.y;
          _scaleStart = d.abs() < 1e-6 ? 1e-6 : d;
        }
        _blk0 = {
          for (final b in pr.blocks)
            if (b.ids.isNotEmpty && b.ids.every(ids.contains)) b: b.w
        };
      }
    } else if (kind == 'vertex' && vertPlot != null) {
      _eng = SnapEngine.build(pr, snapS, vp.k, {vertPlot!});
    }
  }

  void _setObj(Obj o) {
    final i = pr.objs.indexWhere((e) => e.id == o.id);
    if (i >= 0) pr.objs[i] = o;
  }

  void dragUpdate(String kind, ui.Offset s) {
    final w = vp.s2w(s);
    if (_dragLast == null) return;
    if (kind == 'move' && _startW != null && _f0 != null && _eng != null) {
      if (!_dragMoved) {
        pr.pushUndo();
        _dragMoved = true;
      }
      final raw = w - _startW!;
      final sh = Features();
      for (final p in _f0!.pts) {
        sh.pts.add(p + raw);
      }
      for (final sg in _f0!.segs) {
        sh.segs.add([sg[0] + raw, sg[1] + raw]);
      }
      P? ref;
      if (sh.pts.isNotEmpty) {
        final bb = boundsOf(sh.pts);
        ref = P(bb.x0, bb.y0);
      }
      final r = _eng!.snapMove(sh, last: _lastSnap, gridRef: ref);
      _lastSnap = r;
      final tot = raw + r.t;
      for (final e in _orig.entries) {
        final c = e.value.clone()..apply(Xf.move(tot.x, tot.y));
        _setObj(c);
      }
      snapMark = r.mark;
      snapK = r.kind;
      _snappedEnd = r.kind != SnapKind.none && r.kind != SnapKind.grid;
      notifyListeners();
    } else if ((kind == 'scale' || kind == 'rotate') && _scaleAnchor != null && _orig.isNotEmpty) {
      if (!_dragMoved) {
        pr.pushUndo();
        _dragMoved = true;
      }
      final a = _scaleAnchor!;
      Xf xf;
      double uni = 1;
      if (kind == 'rotate') {
        var deg = (m.atan2(w.y - a.y, w.x - a.x) - m.atan2(_grabW.y - a.y, _grabW.x - a.x)) * r2d;
        deg = ((deg % 360) + 540) % 360 - 180;
        final sn = (deg / 15).round() * 15.0;
        if ((deg - sn).abs() < 2.5) deg = sn; // التصاق كل 15°
        xf = Xf.rotate(deg, a);
        toast = '${deg.round()}°';
      } else if (_scaleCorner < 4) {
        uni = (w.distTo(a) / _scaleStart).clamp(.05, 60.0).toDouble();
        xf = Xf.scale(uni, a);
        toast = '×${fmtNum(uni, 2)}';
      } else if (_scaleCorner == 4 || _scaleCorner == 7) {
        final kx = ((w.x - a.x) / _scaleStart).clamp(.05, 60.0).toDouble();
        xf = Xf(kx, 0, 0, 1, a.x * (1 - kx), 0);
        toast = 'العرض ×${fmtNum(kx, 2)}';
      } else {
        final ky = ((w.y - a.y) / _scaleStart).clamp(.05, 60.0).toDouble();
        xf = Xf(1, 0, 0, ky, 0, a.y * (1 - ky));
        toast = 'الطول ×${fmtNum(ky, 2)}';
      }
      for (final e in _orig.entries) {
        final c = e.value.clone();
        c.apply(xf);
        _setObj(c);
      }
      if (kind == 'scale' && _scaleCorner < 4) _blk0.forEach((b, w0) => b.w = rd(w0 * uni));
      notifyListeners();
    } else if (kind == 'vertex' && vertPlot != null && _eng != null) {
      final p = pr.byId(vertPlot!);
      if (p is Plot) {
        if (!_dragMoved) {
          pr.pushUndo();
          _dragMoved = true;
        }
        final r = _eng!.snapPointAt(w);
        final sp = w + r.t;
        final exact = r.kind != SnapKind.none && r.kind != SnapKind.grid;
        pr.movePlotVertex(p, vertIdx, exact ? sp : _r(sp));
        snapMark = r.kind == SnapKind.none || r.kind == SnapKind.grid ? null : r.mark;
        notifyListeners();
      }
    } else if (kind == 'img') {
      imgDragUpdate(s);
    }
  }

  void dragEnd(String kind) {
    if (kind == 'move' && _dragMoved) {
      final ids = sel.toSet();
      if (!_snappedEnd) {
        if (pr.stickRoad && pr.stickMoved(ids, 10 / vp.k)) say('التصق الرصيف بالشارع');
        for (final o in pr.objsOf(ids)) {
          _roundObj(o);
        }
      } else {
        say(_snapName(snapK));
      }
      _warnOverlap(ids);
      changed();
    } else if ((kind == 'scale' || kind == 'rotate') && _dragMoved) {
      for (final o in pr.objsOf(sel)) {
        _roundObj(o);
      }
      toast = null;
      _warnOverlap(sel.toSet());
      changed();
    } else if (kind == 'vertex' && _dragMoved) {
      changed();
    } else if (kind == 'img' && _dragMoved) {
      changed();
    }
    _dragLast = null;
    _startW = null;
    _dragMoved = false;
    vertPlot = null;
    snapMark = null;
    _eng = null;
    _f0 = null;
    _orig = {};
    _scaleAnchor = null;
    _blk0 = {};
    notifyListeners();
  }

  String _snapName(SnapKind k) {
    switch (k) {
      case SnapKind.vertex:
        return 'التصاق: رأس برأس';
      case SnapKind.edgeEdge:
        return 'التصاق: ضلع بضلع';
      case SnapKind.edge:
        return 'التصاق: على الحافة';
      case SnapKind.mid:
        return 'التصاق: منتصف';
      case SnapKind.align:
        return 'محاذاة';
      default:
        return 'التصاق';
    }
  }

  void _warnOverlap(Set<int> ids) {
    final mv = pr.objsOf(ids).whereType<Plot>().toList();
    if (mv.isEmpty) return;
    for (final p in pr.plots) {
      if (ids.contains(p.id) || !pr.live(p)) continue;
      final bp = p.bounds;
      for (final q in mv) {
        if (bp.hits(q.bounds) && plotsOverlap(p.pts, q.pts)) {
          say('تنبيه: تداخل بين القطعة ${q.no} والقطعة ${p.no}');
          return;
        }
      }
    }
  }

  void _roundObj(Obj o) {
    if (o is Plot) {
      o.pts = o.pts.map((e) => P(rd(e.x), rd(e.y))).toList();
    } else if (o is Road) {
      o.pts = o.pts.map((e) => P(rd(e.x), rd(e.y))).toList();
    }
  }

  // ---------------------------------------------------------------- الإطار
  P? _boxA;
  void boxStart(ui.Offset s) {
    _boxA = vp.s2w(s);
    boxSel = Box(_boxA!.x, _boxA!.y, _boxA!.x, _boxA!.y);
  }

  void boxMove(ui.Offset s) {
    if (_boxA == null) return;
    final b = vp.s2w(s);
    boxSel = Box(m.min(_boxA!.x, b.x), m.min(_boxA!.y, b.y), m.max(_boxA!.x, b.x), m.max(_boxA!.y, b.y));
    notifyListeners();
  }

  void boxEnd() {
    if (boxSel != null) {
      final ids = pickInBox(pr, boxSel!);
      sel = multi ? {...sel, ...ids} : ids.toSet();
    }
    boxSel = null;
    _boxA = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------- عمليات المحدد
  bool get hasSel => sel.isNotEmpty;
  List<Obj> get selObjs => pr.objsOf(sel);

  void nudge(double dx, double dy) {
    if (sel.isEmpty) return;
    edit(() => pr.move(sel, dx, dy));
  }

  void rot90({bool ccw = true}) {
    if (sel.isEmpty) return;
    edit(() => pr.rotate90(sel, ccw: ccw));
  }

  // ---------------------------------------------------------------- تعبئة بلوك بنقرة
  double fillW = 15, fillL = 20, fillMargin = 0, fillSidewalk = 3;
  int fillRows = 2, fillCols = 5, fillCount = 0;
  String fillAlong = 'w';

  Future<void> startFill() async {
    final v = await ask?.call('تعبئة بلوك بالقطع', [
      Fld.num('w', 'العرض (م)', fillW),
      Fld.num('l', 'الطول (م)', fillL),
      Fld.num('r', 'عدد الصفوف (0 = تلقائي من الطول)', fillRows.toDouble()),
      Fld.num('c', 'عدد الأعمدة (0 = تلقائي من العرض)', fillCols.toDouble()),
      Fld.num('n', 'عدد القطع (0 = الكل: صفوف × أعمدة)', fillCount.toDouble()),
      Fld.num('sw', 'عرض الرصيف (م) — يُترك فارغاً بين الشارع والقطع (0 = بلا رصيف)', fillSidewalk),
      Fld.num('mg', 'تراجع إضافي عن حافة الشارع (م)', fillMargin),
      const Fld.choice('al', 'اتجاه الأعمدة', 'w', {
        'w': 'الأعمدة على امتداد البلوك الطويل',
        'l': 'الأعمدة على امتداد البلوك القصير',
      }),
    ]);
    if (v == null) return;
    fillW = v['w'] as double;
    fillL = v['l'] as double;
    fillRows = (v['r'] as double).round().clamp(0, 200).toInt();
    fillCols = (v['c'] as double).round().clamp(0, 200).toInt();
    fillCount = (v['n'] as double).round().clamp(0, 5000).toInt();
    fillSidewalk = (v['sw'] as double).clamp(0, 50).toDouble();
    fillMargin = v['mg'] as double;
    fillAlong = v['al'] as String;
    draft = [];
    tool = 'fill';
    say('انقر داخل البلوك المحاط بشوارع');
    notifyListeners();
  }

  void _fillAt(P at) {
    final r = fillBlock(pr, at,
        w: fillW, l: fillL, rows: fillRows, cols: fillCols, count: fillCount, margin: fillMargin, sidewalk: fillSidewalk, wAlongLong: fillAlong == 'w');
    if (r.error != null) {
      say(r.error!);
      return;
    }
    if (r.plots.isEmpty) {
      say('لم تُضف أي قطعة');
      return;
    }
    final ids = <int>{};
    edit(() {
      for (final pts in r.plots) {
        ids.add(pr.addPlot(pts.map((e) => P(rd(e.x), rd(e.y))).toList()).id);
      }
      if (fillSidewalk > 0) pr.addSidewalk(ids, fillSidewalk);
      sel = ids;
    });
    say(fillSidewalk > 0
        ? 'أُضيفت ${ids.length} قطعة مع رصيف ${fillSidewalk.toStringAsFixed(1)} م'
        : 'أُضيفت ${ids.length} قطعة بالتساوي وملتصقة بحدود البلوك');
  }

  // ---------------------------------------------------------------- الصورة الجوية
  Future<void> aerialDlg() async {
    final g = pr.geo;
    final cur = g == null ? '' : '${g.lat.toStringAsFixed(6)}, ${g.lng.toStringAsFixed(6)}';
    final v = await ask?.call('الصورة الجوية (أقمار صناعية)', [
      Fld.text('coord', 'الإحداثيات: انسخها من خرائط جوجل (24.7136, 46.6753). تُثبَّت عند مركز الشاشة الحالي', cur),
      Fld.choice('pv', 'المصدر', g?.provider ?? 'google', {
        'google': 'جوجل — أقمار صناعية بدون أسماء',
        'esri': 'Esri — بديل مجاني',
        'gmap': 'جوجل — خريطة شوارع',
        'esrist': 'Esri — خريطة شوارع',
        'osm': 'OpenStreetMap — خريطة شوارع',
      }),
      Fld.num('op', 'الشفافية % (100 = معتمة)', ((g?.opacity ?? 1) * 100).roundToDouble()),
      const Fld.num('dx', 'إزاحة الصورة شرقاً (م) للضبط الدقيق', 0),
      const Fld.num('dy', 'إزاحة الصورة شمالاً (م) للضبط الدقيق', 0),
      Fld.choice('st', 'الحالة', 'on', {'on': 'مفعّلة ومثبتة', 'off': 'إخفاء', 'del': 'حذف الصورة الجوية'}),
    ]);
    if (v == null) return;
    final st = v['st'] as String;
    if (st == 'del') {
      edit(() => pr.geo = null);
      return;
    }
    final txt = (v['coord'] as String).trim();
    final op = ((v['op'] as double) / 100).clamp(.05, 1.0).toDouble();
    final dx = v['dx'] as double, dy = v['dy'] as double;
    GeoRef? ng = g;
    if (txt != cur) {
      final ll = GeoRef.parse(txt);
      if (ll == null) {
        say('الإحداثيات غير صحيحة. الصيغة: 24.7136, 46.6753');
        return;
      }
      final ctr = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
      ng = GeoRef(lat: ll.$1, lng: ll.$2, wx: rd(ctr.x), wy: rd(ctr.y));
    }
    if (ng == null) {
      say('أدخل الإحداثيات أولاً');
      return;
    }
    ng.provider = v['pv'] as String;
    ng.opacity = op;
    ng.on = st == 'on';
    ng.wx += dx;
    ng.wy -= dy;
    aerial.retry();
    edit(() => pr.geo = ng);
    say(ng.on ? 'تم تثبيت الصورة الجوية، ابنِ فوقها' : 'أُخفيت الصورة الجوية');
  }

  // ---------------------------------------------------------------- شوارع من خرائط الشوارع (OSM)
  bool osmBusy = false;

  Future<void> importStreets() async {
    final g = pr.geo;
    if (g == null) return say('ثبّت الصورة الجوية أولاً (القائمة ← الصورة الجوية) ليُعرف موقع المخطط على الأرض');
    if (canvas == ui.Size.zero || osmBusy) return;
    final v = await ask?.call('استيراد الشوارع من الخريطة', [
      const Fld.num('fw', 'عرض موحّد لكل الشوارع (م) — 0 = من بيانات الخريطة أو حسب نوع الشارع', 0),
      const Fld.check('svc', 'تضمين الشوارع الخدمية والضيقة', false),
    ]);
    if (v == null) return;
    final a = vp.s2w(ui.Offset.zero), b = vp.s2w(ui.Offset(canvas.width, canvas.height));
    final x0 = m.min(a.x, b.x), x1 = m.max(a.x, b.x), y0 = m.min(a.y, b.y), y1 = m.max(a.y, b.y);
    if (m.max(x1 - x0, y1 - y0) > 2500) return say('المنطقة الظاهرة كبيرة. قرّب الشاشة إلى أقل من 2.5 كم');
    const pad = 30.0;
    final c1 = g.toLatLng(P(x0 - pad, y1 + pad)), c2 = g.toLatLng(P(x1 + pad, y0 - pad));
    final q = osmQuery(m.min(c1.$1, c2.$1), m.min(c1.$2, c2.$2), m.max(c1.$1, c2.$1), m.max(c1.$2, c2.$2), service: v['svc'] == true);
    osmBusy = true;
    say('جارٍ تنزيل الشوارع...');
    try {
      final j = await fetchOverpass(q);
      final roads = osmRoadsFromJson(j, g, fixedWidth: v['fw'] as double, x0: x0 - pad, y0: y0 - pad, x1: x1 + pad, y1: y1 + pad);
      if (roads.isEmpty) {
        say('لم يُعثر على شوارع في هذه المنطقة');
      } else {
        final ids = <int>{};
        edit(() {
          for (final r in roads) {
            final pts = r.pts.map((e) => P(rd(e.x), rd(e.y))).toList();
            ids.add(pr.addRoad(pts, rd(r.w), name: r.name, closed: r.closed).id);
          }
          sel = ids;
        });
        final est = roads.where((r) => !r.measured).length;
        say('أُضيف ${roads.length} شارع، منها $est بعرض تقديري. عدّل العرض إن لزم ثم استخدم "تعبئة"');
      }
    } catch (e) {
      say('تعذّر تنزيل الشوارع، تأكد من الإنترنت');
    } finally {
      osmBusy = false;
    }
  }

  // ---------------------------------------------------------------- شوارع بين البلوكات (تملأ كل فراغ)
  double gapSw = 3, gapMinRoad = 3, gapMinGap = 2.5, gapOuter = 0;

  Future<void> buildGapRoads() async {
    final ids = pr.objs.whereType<Plot>().map((e) => e.id).toList();
    if (ids.length < 2) return say('لا توجد بلوكات كافية');
    final v = await ask?.call('شوارع بين البلوكات', [
      Fld.num('sw', 'عرض الرصيف المطلوب (م) — يصغر تلقائياً في الفراغات الضيقة', gapSw),
      Fld.num('mr', 'أقل عرض للشارع (م)', gapMinRoad),
      Fld.num('mg', 'أقل فراغ يُعتبر شارعاً (م)', gapMinGap),
      Fld.num('out', 'شارع خارجي حول كل البلوكات (م) — 0 = بلا', gapOuter),
    ]);
    if (v == null) return;
    gapSw = (v['sw'] as double).clamp(0, 30).toDouble();
    gapMinRoad = (v['mr'] as double).clamp(.5, 60).toDouble();
    gapMinGap = (v['mg'] as double).clamp(.5, 60).toDouble();
    gapOuter = (v['out'] as double).clamp(0, 200).toDouble();
    final cl = pr.clusters(ids);
    final hulls = cl.map((c) => convexHull(pr.plotCorners(c.ids))).toList();
    final r = buildGapStreets(hulls, sidewalk: gapSw, minRoad: gapMinRoad, minGap: gapMinGap, outer: gapOuter);
    if (r.error != null) return say(r.error!);
    final newIds = <int>{};
    edit(() {
      for (final g in r.roads) {
        newIds.add(pr.addRoad([P(rd(g.a.x), rd(g.a.y)), P(rd(g.b.x), rd(g.b.y))], rd(g.w)).id);
      }
      for (int k = 0; k < cl.length; k++) {
        if (r.sidewalk[k] > .05) pr.addSidewalk(cl[k].ids, rd(r.sidewalk[k]));
      }
      sel = newIds;
    });
    final tight = r.roads.where((g) => g.gap < gapSw * 2 + gapMinRoad).length;
    say('أُضيف ${r.roads.length} شارع بين البلوكات${tight > 0 ? '، منها $tight في فراغ ضيق بُني بأقصى ما يتسع' : ''}. البلوكات لم تتحرك');
  }

  // ---------------------------------------------------------------- استخراج الشوارع آلياً من خريطة الشوارع
  double scanW = 12, scanMin = 20, scanSpur = 10;
  int scanTol = 12;
  Raster? _scanRaster;

  Future<void> startScan() async {
    final g = pr.geo;
    if (g == null || !g.on) return say('ثبّت الصورة الجوية أولاً (القائمة ← الصورة الجوية)');
    if (!const {'gmap', 'esrist', 'osm'}.contains(g.provider)) {
      return say('غيّر المصدر إلى "خريطة شوارع" (جوجل أو Esri أو OSM) من نافذة الصورة الجوية');
    }
    if (canvas == ui.Size.zero || osmBusy) return;
    final v = await ask?.call('استخراج الشوارع آلياً', [
      Fld.num('w', 'عرض الشارع (م) — يُعطى لكل الشوارع المستخرجة وتعدّله بعدها', scanW),
      Fld.num('tol', 'حساسية اللون (2–40): ارفعها إن تقطّع الشارع، اخفضها إن التصق بما حوله', scanTol.toDouble()),
      Fld.num('min', 'أقل طول للشارع المستخرج (م)', scanMin),
    ]);
    if (v == null) return;
    scanW = (v['w'] as double).clamp(1, 80).toDouble();
    scanTol = (v['tol'] as double).round().clamp(2, 40).toInt();
    scanMin = (v['min'] as double).clamp(3, 500).toDouble();
    final a = vp.s2w(ui.Offset.zero), b = vp.s2w(ui.Offset(canvas.width, canvas.height));
    osmBusy = true;
    say('جارٍ تنزيل الخريطة...');
    try {
      _scanRaster = await buildRaster(aerial, g, a.x, a.y, b.x, b.y);
    } catch (e) {
      _scanRaster = null;
    } finally {
      osmBusy = false;
    }
    if (_scanRaster == null) {
      say('تعذّر تنزيل الخريطة. قرّب الشاشة (أقل من 1.2 كم) وتأكد من الإنترنت');
      return;
    }
    tool = 'scan';
    draft = [];
    say('انقر على لون الشارع (الأبيض مثلاً) ليُستخرج. كرّر مع لون آخر لفئة أخرى');
    notifyListeners();
  }

  Future<void> _scanAt(P at) async {
    final rs = _scanRaster, g = pr.geo;
    if (rs == null || g == null || osmBusy) return;
    final c = rs.colorAt(g, at);
    if (c == null) return say('انقر داخل المنطقة التي نُزّلت');
    osmBusy = true;
    say('جارٍ استخراج الشوارع...');
    try {
      final wpp = rs.mpp * g.c; // أمتار المخطط لكل بكسل
      final res = await compute(extractRoadPolylines, <String, dynamic>{
        'rgba': rs.rgba,
        'w': rs.w,
        'h': rs.h,
        'r': c.$1,
        'g': c.$2,
        'b': c.$3,
        'tol': scanTol,
        'close': 2,
        'minLen': scanMin / wpp,
        'spur': scanSpur / wpp,
        'simp': m.max(1.0, 1.0 / wpp),
      });
      if (res.isEmpty) {
        say('لم يُستخرج شيء. جرّب رفع الحساسية أو انقر على لون الشارع بدقة');
      } else {
        final ids = <int>{};
        edit(() {
          for (final f in res) {
            final pts = <P>[];
            for (int i = 0; i + 1 < f.length; i += 2) {
              final p = rs.toWorld(g, f[i], f[i + 1]);
              pts.add(P(rd(p.x), rd(p.y)));
            }
            if (pts.length < 2) continue;
            final closed = pts.length > 3 && pts.first.distTo(pts.last) < 1e-6;
            if (closed) pts.removeLast();
            ids.add(pr.addRoad(pts, scanW, closed: closed).id);
          }
          sel = ids;
        });
        say('أُضيف ${ids.length} شارع بعرض ${scanW.toStringAsFixed(1)} م. عدّل العرض لاحقاً لكل شارع');
      }
    } catch (e) {
      say('تعذّر استخراج الشوارع');
    } finally {
      osmBusy = false;
    }
  }

  // ---------------------------------------------------------------- إضافة قطعة بالأبعاد
  double lastPlotW = 15, lastPlotL = 20;

  Future<void> addPlotDlg() async {
    Plot? base;
    if (sel.length == 1) {
      final o = pr.byId(sel.first);
      if (o is Plot) base = o;
    }
    final v = await ask?.call('إضافة قطعة', [
      Fld.text('no', 'رقم القطعة (يظهر داخل الدائرة)', pr.nextNo()),
      Fld.num('l', 'الطول (م)', lastPlotL),
      Fld.num('w', 'العرض (م)', lastPlotW),
      const Fld.num('n', 'عدد القطع المتتالية', 1),
      Fld.choice('pos', 'مكان الإضافة', base != null ? 'right' : 'center', {
        'center': 'وسط الشاشة',
        if (base != null) ...{
          'right': 'يمين القطعة المحددة',
          'left': 'يسار القطعة المحددة',
          'below': 'أسفل القطعة المحددة',
          'above': 'أعلى القطعة المحددة',
        },
      }),
    ]);
    if (v == null) return;
    final w = v['w'] as double, l = v['l'] as double;
    if (w <= 0 || l <= 0) {
      say('الطول والعرض يجب أن يكونا أكبر من صفر');
      return;
    }
    final cnt = (v['n'] as double).round().clamp(1, 200).toInt();
    lastPlotW = w;
    lastPlotL = l;
    final noTxt = (v['no'] as String).trim();
    final n0 = int.tryParse(noTxt);
    final pos = v['pos'] as String;
    P o0;
    double sx = w, sy = 0;
    if (base != null && pos != 'center') {
      final b = base.bounds;
      switch (pos) {
        case 'left':
          o0 = P(b.x0 - w, b.y0);
          sx = -w;
          break;
        case 'below':
          o0 = P(b.x0, b.y1);
          sx = 0;
          sy = l;
          break;
        case 'above':
          o0 = P(b.x0, b.y0 - l);
          sx = 0;
          sy = -l;
          break;
        default:
          o0 = P(b.x1, b.y0);
      }
    } else {
      final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
      o0 = P((c.x - w * cnt / 2).roundToDouble(), (c.y - l / 2).roundToDouble());
    }
    final ids = <int>{};
    edit(() {
      for (int i = 0; i < cnt; i++) {
        final String? no = noTxt.isEmpty ? null : (n0 != null ? '${n0 + i}' : (i == 0 ? noTxt : null));
        final p = pr.addPlotSized(P(rd(o0.x + sx * i), rd(o0.y + sy * i)), w, l, no: no);
        ids.add(p.id);
      }
      sel = ids;
    });
    _warnOverlap(ids);
  }

  Future<void> alignDlg() async {
    if (sel.length < 2) {
      say('حدد عنصرين على الأقل');
      return;
    }
    final v = await ask?.call('محاذاة وتوزيع', [
      const Fld.choice('m', 'الإجراء', 'left', {
        'left': 'محاذاة إلى اليسار',
        'right': 'محاذاة إلى اليمين',
        'top': 'محاذاة إلى الأعلى',
        'bottom': 'محاذاة إلى الأسفل',
        'vcenter': 'توسيط على محور رأسي',
        'hcenter': 'توسيط على محور أفقي',
        'dh': 'توزيع متساوٍ أفقياً (3 فأكثر)',
        'dv': 'توزيع متساوٍ رأسياً (3 فأكثر)',
      }),
    ]);
    if (v == null) return;
    final mode = v['m'] as String;
    edit(() {
      if (mode == 'dh') {
        pr.distributeObjs(sel, horizontal: true);
      } else if (mode == 'dv') {
        pr.distributeObjs(sel, horizontal: false);
      } else {
        pr.alignObjs(sel, mode);
      }
    });
  }

  PlotStats get stats => plotStats(pr);

  Future<void> rotateCustom() async {
    if (sel.isEmpty) return;
    final v = await ask?.call('تدوير', [const Fld.num('a', 'الزاوية بالدرجات (موجب = مع عقارب الساعة)', 15)]);
    if (v == null) return;
    final b = pr.boundsOfIds(sel)!;
    edit(() => pr.rotateBy(sel, v['a'] as double, b.center));
  }

  Future<void> scaleCustom() async {
    if (sel.isEmpty) return;
    final v = await ask?.call('تكبير / تصغير', [const Fld.num('k', 'معامل القياس', 1.1)]);
    if (v == null || (v['k'] as double) <= 0) return;
    final b = pr.boundsOfIds(sel)!;
    edit(() => pr.scaleAbout(sel, v['k'] as double, b.center));
  }

  void mirrorH() {
    if (sel.isNotEmpty) edit(() => pr.mirrorHorizontal(sel));
  }

  void mirrorV() {
    if (sel.isNotEmpty) edit(() => pr.mirrorVertical(sel));
  }

  void duplicate() {
    if (sel.isEmpty) return;
    final b = pr.boundsOfIds(sel)!;
    final off = m.max(b.w, 1) * .1 + 1;
    edit(() => sel = pr.copy(sel, off, off).toSet());
  }

  Future<void> copyTo() async {
    if (sel.isEmpty) return;
    final v = await ask?.call('نسخ متعدد', [const Fld.num('n', 'عدد النسخ', 1), const Fld.num('dx', 'الإزاحة أفقياً (م)', 20), const Fld.num('dy', 'الإزاحة عمودياً (م)', 0)]);
    if (v == null) return;
    final n = (v['n'] as double).round().clamp(1, 200);
    edit(() {
      final all = <int>{};
      for (int i = 1; i <= n; i++) {
        final ids = pr.copy(sel, (v['dx'] as double) * i, (v['dy'] as double) * i);
        all.addAll(ids);
      }
      sel = all;
    });
  }

  void deleteSel() {
    if (sel.isEmpty) return;
    edit(() {
      pr.delete(sel);
      sel = {};
    });
  }

  Future<void> sidewalkDlg() async {
    final pl = selObjs.whereType<Plot>().map((e) => e.id).toList();
    if (pl.isEmpty) return say('حدد قطعاً أولاً');
    final cur = pr.blockOf(pl);
    final v = await ask?.call('رصيف للبلوك', [Fld.num('w', 'عرض الرصيف (م)', cur?.w ?? 3)]);
    if (v == null) return;
    final w = v['w'] as double;
    edit(() {
      if (w <= 0) {
        pr.removeSidewalk(pl);
      } else {
        pr.addSidewalk(pl, w);
      }
    });
  }

  Future<void> roadAroundDlg() async {
    final pl = selObjs.whereType<Plot>().map((e) => e.id).toList();
    if (pl.isEmpty) return say('حدد قطعة أو أكثر');
    final multiBlocks = pr.clusters(pl).length > 1;
    final v = await ask?.call('شارع حول البلوك', [
      const Fld.num('w', 'عرض الشارع (م)', 12),
      Fld.num('gap', 'المسافة من القطع (عرض الرصيف)', pr.gapFor(pl)),
      const Fld.num('r', 'نصف قطر تدوير الزوايا (م)', 0),
      const Fld.text('n', 'اسم الشارع (اختياري)'),
      if (multiBlocks) const Fld.check('mid', 'شارع بين البلوكات', true),
      if (multiBlocks) const Fld.check('adj', 'اضبط المسافة بين البلوكات = عرض الشارع', true),
    ]);
    if (v == null) return;
    pr.pushUndo();
    final r = pr.roadAround(pl, v['w'] as double, v['gap'] as double,
        cornerR: v['r'] as double, middle: v['mid'] != false, adjust: v['adj'] != false, name: v['n'] as String);
    if (!r.ok) {
      pr.undo();
      say(r.err!);
      return;
    }
    if (pr.lastNote != null) say(pr.lastNote!);
    // بعد الشارع: ضع الرصيف على الجهة الخارجية ليلتصق
    changed();
  }

  Future<void> _tapSide(P w) async {
    final pl = selObjs.whereType<Plot>().map((e) => e.id).toList();
    if (pl.isEmpty) {
      say('حدد البلوك أولاً');
      setTool('select');
      return;
    }
    final h = convexHull(pr.plotCorners(pl));
    if (h.length < 3) return;
    final i = pr.hullEdgeAt(h, w);
    final v = await ask?.call('شارع على جهة', [const Fld.num('w', 'العرض (م)', 12), Fld.num('gap', 'المسافة (عرض الرصيف)', pr.gapFor(pl)), const Fld.text('n', 'الاسم (اختياري)')]);
    if (v == null) return;
    edit(() {
      final r = pr.roadOnSide(pl, i, v['w'] as double, v['gap'] as double, name: v['n'] as String);
      if (r.ok) sel = {r.v!.id};
    });
    setTool('select');
  }

  Future<void> _tapCorner(P w) async {
    final pl = selObjs.whereType<Plot>().toList();
    if (pl.length != 1) {
      say('حدد قطعة واحدة أولاً');
      setTool('select');
      return;
    }
    final p = pl.first;
    int bi = -1;
    double bd = tolWorld * 2;
    for (int i = 0; i < p.pts.length; i++) {
      final d = p.pts[i].distTo(w);
      if (d < bd) {
        bd = d;
        bi = i;
      }
    }
    if (bi < 0) return say('اضغط أقرب إلى زاوية');
    final v = await ask?.call('تعديل الزاوية', [
      const Fld.choice('mode', 'النوع', 'rect90', {'rect90': 'زاوية قائمة 90°', 'angle': 'زاوية محددة', 'chamfer': 'شطف', 'fillet': 'تدوير (قوس)'}),
      const Fld.num('val', 'الزاوية (درجة) — لنوع زاوية محددة', 90),
      const Fld.choice('mv', 'ما الذي يتحرك', 'vertex', {'vertex': 'الرأس نفسه', 'next': 'الرأس التالي', 'prev': 'الرأس السابق'}),
      const Fld.num('d', 'مسافة الشطف (م)', 2),
      const Fld.num('r', 'نصف قطر التدوير (م)', 3),
      const Fld.check('all', 'طبّق التدوير على كل الزوايا', false),
    ]);
    if (v == null) return;
    final cp = CornerParams(mode: v['mode'] as String, val: v['val'] as double, mv: v['mv'] as String, d: v['d'] as double, r: v['r'] as double, all: v['all'] == true);
    final r = pr.cornerCalc(p.pts, bi, cp);
    if (!r.ok) return say(r.err!);
    edit(() => pr.applyPoints(p, r.v!));
    say('تم تعديل الزاوية');
  }

  Future<void> gridDlg() async {
    final v = await ask?.call('مولّد قطع', [
      const Fld.num('rows', 'عدد الصفوف', 2),
      const Fld.num('cols', 'عدد الأعمدة', 5),
      const Fld.num('w', 'عرض القطعة (م)', 10),
      const Fld.num('h', 'طول القطعة (م)', 20),
      const Fld.num('rot', 'تدوير (درجة)', 0),
      Fld.num('start', 'رقم أول قطعة', double.parse(pr.nextNo())),
    ]);
    if (v == null) return;
    final rows = (v['rows'] as double).round().clamp(1, 60), cols = (v['cols'] as double).round().clamp(1, 60);
    final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
    final w = v['w'] as double, h = v['h'] as double;
    final o = P(rd((c.x - cols * w / 2).roundToDouble()), rd((c.y - rows * h / 2).roundToDouble()));
    edit(() => sel = pr.addGrid(o, rows, cols, w, h, rotDeg: v['rot'] as double, startNo: (v['start'] as double).round()).map((e) => e.id).toSet());
  }

  Future<void> autoDims() async {
    if (sel.isEmpty) return;
    edit(() => pr.autoDimensions(sel, pr.page.scale * 4 / 1000));
  }

  // ---------------------------------------------------------------- الأرقام المعروضة
  void setLabel(Plot p, String key, String value) {
    edit(() {
      p.freezeLabels();
      p.lab[key] = value;
    });
  }

  void resetLabels(Plot p) => edit(p.clearLabels);

  Future<void> renumber() async {
    final pl = pr.plots.where((p) => pr.free(p)).toList();
    if (pl.isEmpty) return;
    final v = await ask?.call('ترقيم القطع', [
      const Fld.num('start', 'ابدأ من', 1),
      const Fld.choice('ord', 'الترتيب', 'rows', {'rows': 'صفوف (من الأعلى لليسار)', 'cols': 'أعمدة'})
    ]);
    if (v == null) return;
    final cols = v['ord'] == 'cols';
    final tol = pl.map((p) => m.min(p.bounds.w, p.bounds.h)).reduce(m.min) * .5;
    pl.sort((a, b) {
      final ca = a.center, cb = b.center;
      final pa = cols ? ca.x : ca.y, pb = cols ? cb.x : cb.y;
      if ((pa - pb).abs() > tol) return pa.compareTo(pb);
      return (cols ? ca.y : ca.x).compareTo(cols ? cb.y : cb.x);
    });
    int n = (v['start'] as double).round();
    edit(() {
      for (final p in pl) {
        p.no = '${n++}';
      }
    });
  }

  // ---------------------------------------------------------------- الطبقات
  void toggleLayer(Layer l, {bool? visible, bool? locked}) {
    pr.pushUndo();
    if (visible != null) l.visible = visible;
    if (locked != null) l.locked = locked;
    changed();
  }

  void unlockAll() {
    pr.pushUndo();
    for (final l in pr.layers) {
      l.locked = false;
      l.visible = true;
    }
    for (final o in pr.objs) {
      o.locked = false;
      o.hidden = false;
    }
    changed();
    say('تم فتح كل الطبقات');
  }

  int get lockedCount => pr.layers.where((l) => l.locked).length + pr.objs.where((o) => o.locked).length;

  void lockSel(bool v) {
    if (sel.isEmpty) return;
    edit(() {
      for (final o in selObjs) {
        o.locked = v;
      }
      if (v) sel = {};
    });
  }

  // ---------------------------------------------------------------- الصورة المرجعية
  Future<void> addImageFromPicker() async {
    final f = await IoService.pick(image: true);
    if (f == null) return;
    try {
      final codec = await ui.instantiateImageCodec(f.bytes);
      final fr = await codec.getNextFrame();
      final asp = fr.image.width / fr.image.height;
      final key = 'img${DateTime.now().millisecondsSinceEpoch}';
      final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
      final wM = (canvas.width / vp.k) * .7;
      pr.pushUndo();
      final o = pr.addImage(key, base64Encode(f.bytes), asp, c, wM, f.name)!;
      await imgs.ensure(pr);
      sel = {};
      imgEdit = o.id;
      tool = 'select';
      changed();
      say('وضع تحرير الصورة: اسحب لتحريكها أو اسحب الزوايا لتغيير الحجم');
    } catch (_) {
      say('تعذر قراءة الصورة');
    }
  }

  ImageObj? get imgObj => imgEdit == null ? null : pr.byId(imgEdit!) as ImageObj?;

  ImgDrag imgMode = ImgDrag.none;
  int imgCorner = 0;

  void imgDragBegin(ui.Offset s) {
    final o = imgObj;
    if (o == null) return;
    imgMode = ImgDrag.none;
    final cs = o.corners;
    for (int i = 0; i < 4; i++) {
      if ((vp.w2s(cs[i]) - s).distance < 26) {
        imgMode = ImgDrag.corner;
        imgCorner = i;
      }
    }
    if (imgMode == ImgDrag.none) imgMode = ImgDrag.move;
    pr.pushUndo();
    _dragMoved = true;
    _dragLast = vp.s2w(s);
  }

  /// هل لمس شاشة عند s يبدأ سحب الصورة؟ (داخلها أو على زاويتها)
  bool imgTouch(ui.Offset s) {
    final o = imgObj;
    if (o == null) return false;
    final w = vp.s2w(s);
    if (o.hit(w, 0)) return true;
    for (final c in o.corners) {
      if ((vp.w2s(c) - s).distance < 30) return true;
    }
    return false;
  }

  void imgDragUpdate(ui.Offset s) {
    final o = imgObj;
    if (o == null || _dragLast == null) return;
    final w = vp.s2w(s);
    if (imgMode == ImgDrag.move) {
      final d = w - _dragLast!;
      o.c = o.c + d;
      _dragLast = w;
    } else if (imgMode == ImgDrag.corner) {
      final c0 = o.corners[imgCorner];
      final d0 = c0.distTo(o.c), d1 = w.distTo(o.c);
      if (d0 > 1e-6 && d1 > 1e-6) {
        final k = (d1 / d0).clamp(.2, 5.0);
        o.w *= k;
        o.h *= k;
      }
    }
    notifyListeners();
  }

  void imgScale(double k) {
    final o = imgObj;
    if (o == null) return;
    edit(() {
      o.w *= k;
      o.h *= k;
    });
  }

  void imgRot90() {
    final o = imgObj;
    if (o != null) edit(() => o.rot = mod360(o.rot + 90));
  }

  void imgTilt(double d) {
    final o = imgObj;
    if (o != null) edit(() => o.rot = mod360(o.rot + d));
  }

  void imgOpacity(double v) {
    final o = imgObj;
    if (o != null) {
      o.opacity = v.clamp(.1, 1.0);
      changed();
    }
  }

  void imgFit() {
    final o = imgObj;
    if (o == null) return;
    final pg = pr.page;
    final k = m.min(pg.wM * .95 / o.w, pg.hM * .95 / o.h);
    edit(() {
      o.w *= k;
      o.h *= k;
      o.c = P(pg.ox + pg.wM / 2, pg.oy + pg.hM / 2);
    });
  }

  void imgDone() {
    imgEdit = null;
    notifyListeners();
  }

  void imgEditExisting() {
    final o = pr.objs.whereType<ImageObj>().where(pr.live).firstOrNull;
    if (o == null) return say('لا توجد صورة مرجعية');
    imgEdit = o.id;
    sel = {};
    tool = 'select';
    notifyListeners();
  }

  void imgRemove() {
    final o = imgObj;
    if (o == null) return;
    edit(() {
      pr.objs.remove(o);
      pr.images.remove(o.key);
      imgEdit = null;
    });
  }

  // ---------------------------------------------------------------- مشروع / ملفات
  Future<void> newProject() async {
    pr = Project();
    sel = {};
    draft = [];
    imgEdit = null;
    changed();
    fitPaper();
  }

  Future<void> openFile() async {
    final f = await IoService.pick();
    if (f == null) return;
    try {
      pr = importProject(utf8.decode(f.bytes));
      snapS.loadJson(pr.snapCfg);
      pr.clearHistory();
      await imgs.ensure(pr);
      sel = {};
      draft = [];
      imgEdit = null;
      changed();
      fitPaper();
      say('تم فتح ${f.name}');
    } catch (e) {
      say('ملف غير صالح');
    }
  }

  String get safeName {
    final n = pr.name.replaceAll(RegExp(r'[^\p{L}\p{N} ._-]', unicode: true), '').trim();
    return n.isEmpty ? 'مخطط' : n;
  }

  Future<void> saveProject() async {
    final p = await IoService.save('$safeName.lmap', utf8Bytes(pr.encode()));
    if (p != null) say('تم الحفظ في الهاتف');
  }

  bool busy = false;

  Future<void> export(String kind) async {
    if (busy) return;
    double dpi = kMaxDpi;
    if (kind == 'pdf' || kind == 'png') {
      final v = await ask?.call(kind == 'pdf' ? 'جودة ملف PDF' : 'جودة الصورة', [
        const Fld.choice('q', 'الدقة', 'max', {
          'max': 'أعلى جودة (600 dpi) — أبطأ وأكبر حجماً',
          'hi': 'عالية جداً (450 dpi)',
          'mid': 'عالية (300 dpi) — مناسبة للطباعة',
          'low': 'عادية (150 dpi) — سريعة وصغيرة',
        }),
      ]);
      if (v == null) return;
      dpi = const {'max': 600.0, 'hi': 450.0, 'mid': 300.0, 'low': 150.0}[v['q']] ?? kMaxDpi;
    }
    busy = true;
    say('جارٍ التجهيز…');
    try {
      await imgs.ensure(pr);
      String? p;
      String note = '';
      switch (kind) {
        case 'pdf':
          p = await IoService.save('$safeName.pdf', await exportPdf(pr, exportPal, imgs, dpi: dpi, progress: say));
          note = ' • ${lastExportDpi.round()} dpi';
          break;
        case 'png':
          p = await IoService.save('$safeName.png', await exportPng(pr, exportPal, imgs, dpi: dpi, progress: say));
          note = ' • ${lastExportDpi.round()} dpi';
          break;
        case 'svg':
          note = ' • متجهي بلا حدود للدقة';
          p = await IoService.save('$safeName.svg', exportSvgBytes(pr, exportPal));
          break;
        case 'dxf':
          p = await IoService.save('$safeName.dxf', exportDxf(pr));
          break;
        case 'csv':
          p = await IoService.save('$safeName.csv', utf8Bytes(plotsCsv(pr)));
          break;
      }
      say(p == null ? 'أُلغي الحفظ' : 'تم الحفظ في الهاتف$note');
    } catch (e) {
      say('فشل التصدير: $e');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------- إعدادات
  void setPage(void Function(PageSetup) fn) {
    pr.pushUndo();
    fn(pr.page);
    changed();
  }

  void setPal(String key, int? v) {
    pr.pushUndo();
    v == null ? pr.pal.remove(key) : pr.pal[key] = v;
    changed();
  }

  void toggleDark() {
    dark = !dark;
    notifyListeners();
  }

  void setOpt(void Function() fn) {
    fn();
    changed();
  }

  @override
  void dispose() {
    _saveT?.cancel();
    _toastT?.cancel();
    super.dispose();
  }
}
