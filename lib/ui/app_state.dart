// حالة التطبيق: المشروع والعرض والأدوات والتحديد. وكل العمليات القابلة للتراجع.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as m;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../core/geom.dart';
import '../core/legacy.dart';
import '../core/model.dart';
import '../core/numbers.dart';
import '../core/project_store.dart';
import '../core/project.dart';
import '../core/sides.dart';
import '../core/splitdraw.dart';
import '../core/snap.dart';
import '../core/snap_engine.dart';
import '../core/stats.dart';
import '../core/subdivide.dart';
import '../render/export.dart';
import '../render/ivory.dart' show contentBox, fitPage, kPanelMm;
import '../render/palette.dart';
import '../render/scene.dart';
import 'dialogs.dart';
import 'io_service.dart';

typedef AskFn = Future<Map<String, dynamic>?> Function(String title, List<Fld> fields);
enum ImgDrag { none, move, corner }

const kToolNames = {
  'select': 'تحديد',
  'box': 'تحديد بإطار',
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
  'split': 'تقسيم بالرسم',
};

class AppState extends ChangeNotifier {
  Project pr = Project();
  Vp vp = Vp(3, 0, 0);
  ui.Size canvas = ui.Size.zero;
  final ImgStore imgs = ImgStore();
  Set<int> sel = {};
  String tool = 'select';
  int? splitTarget; // رقم القطعة التي يجري تقسيمها بالرسم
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
  ProjectStore? store;
  String curId = '';
  bool _dirty = false;
  bool _switching = false;

  Future<void> init() async {
    String? warn;
    try {
      final d = await IoService.docsDir();
      final st = ProjectStore(Directory('${d.path}/projects'));
      await st.load(legacy: File('${d.path}/autosave.lmap'));
      store = st;
      if (st.legacyFailed) warn = 'تعذرت قراءة الحفظ القديم (الملف باقٍ ولم يُحذف)';
      final order = [if (st.current != null) st.current!, for (final e in st.items) e.id];
      var opened = false;
      for (final id in order) {
        final p = await st.read(id);
        if (p == null) {
          warn = 'ملف أحد المشاريع تالف ولم يُفتح';
          continue;
        }
        await _adopt(p, id);
        opened = true;
        break;
      }
      if (!opened) await _createProject();
    } catch (_) {
      saveState = 'fail';
      warn = 'تعذر الوصول إلى مساحة الحفظ';
    }
    _ready = true;
    if (warn != null) say(warn);
    notifyListeners();
  }

  /// اجعل [p] المشروع المفتوح وصفّر حالة التحرير.
  Future<void> _adopt(Project p, String id) async {
    pr = p;
    curId = id;
    snapS.loadJson(pr.snapCfg);
    pr.clearHistory();
    sel = {};
    draft = [];
    cursor = null;
    snapMark = null;
    boxSel = null;
    imgEdit = null;
    splitTarget = null;
    tool = 'select';
    saveState = 'ok';
    await imgs.ensure(pr);
    await store?.setCurrent(id);
  }

  Future<void> _createProject() async {
    final st = store!;
    final p = Project()..name = st.nextName();
    p.snapCfg = snapS.toJson();
    final id = st.newId();
    await st.write(id, p.encode(), name: p.name, plots: 0);
    await _adopt(p, id);
  }

  /// احفظ فوراً ما لم يُحفظ بعد (قبل تبديل المشروع وعند خروج التطبيق للخلفية).
  Future<void> flush() async {
    _saveT?.cancel();
    final st = store;
    if (!_dirty || st == null || curId.isEmpty) return;
    _dirty = false;
    final p = pr, id = curId;
    try {
      await st.write(id, p.encode(), name: p.name, plots: p.plots.length);
      if (!_dirty) saveState = 'ok';
    } catch (_) {
      _dirty = true;
      saveState = 'fail';
    }
    notifyListeners();
  }

  Pal get pal {
    final base = pr.printBW ? Pal.bw : (pr.style == 'ivory' ? Pal.ivory : (dark ? Pal.dark : Pal.light));
    return base.withOverrides(pr.pal);
  }

  Pal get exportPal => (pr.printBW ? Pal.bw : (pr.style == 'ivory' ? Pal.ivory : Pal.light)).withOverrides(pr.pal);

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
    _dirty = true;
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 800), flush);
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
    if (t != 'split') splitTarget = null;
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
      case 'select':
      case 'box': {
        if (_hitScaleHandle(s)) break;
        _tapSelect(vp.s2w(s));
        break;
      }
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
      case 'split':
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
      case 'split': {
        if (draft.length < 3) return;
        await _splitDlg(List<P>.from(draft));
        return; // يُفرَّغ الرسم داخل _splitDlg عند النجاح فقط (للمحاولة من جديد عند الخطأ)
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
        // تثبيت الأطوال والمساحة المعروضة كي لا تتغير مع التحجيم، إلا عند تفعيل ربط الأبعاد فتتبع الأرقام الشكل الجديد
        for (final o in _orig.values) {
          if (o is Plot) pr.fixLabels(o);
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

  // ---------------------------------------------------------------- الصورة الجوية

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
    final n0 = int.tryParse(toAsciiDigits(noTxt));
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

  // ---------------------------------------------------------------- ربط الأبعاد بالرسم
  void toggleLinkDims() {
    edit(() => pr.linkDims = !pr.linkDims);
    say(pr.linkDims
        ? 'ربط الأبعاد مفعّل: التحجيم يغيّر الأرقام المعروضة معه، وتعديل الأضلاع من الخصائص يغيّر الشكل فعلياً'
        : 'ربط الأبعاد معطّل: الأرقام المعروضة ثابتة عند التحجيم، وتعديلها من الخصائص يغيّر النص فقط');
  }

  // ---------------------------------------------------------------- قطعة بثلاثة أضلاع
  Future<void> threeSidesDlg() async {
    final v = await ask?.call('قطعة بثلاثة أضلاع (يُحسب الرابع تلقائياً)', [
      Fld.text('no', 'رقم القطعة', pr.nextNo()),
      Fld.num('l1', 'الضلع الأيسر (م)', lastPlotL),
      Fld.num('l2', 'الضلع العلوي (م)', lastPlotW),
      Fld.num('l3', 'الضلع الأيمن (م)', lastPlotL),
      const Fld.num('a1', 'الزاوية عند أعلى اليسار (°) — اتركها 90 إن كانت قائمة', 90),
      const Fld.num('a2', 'الزاوية عند أعلى اليمين (°) — اتركها 90 إن كانت قائمة', 90),
    ]);
    if (v == null) return;
    final pts = threeSidePlot(v['l1'] as double, v['l2'] as double, v['l3'] as double, v['a1'] as double, v['a2'] as double);
    if (pts == null) {
      say('هذه المدخلات لا تكوّن شكلاً صحيحاً، تأكد من الأطوال والزوايا (بين 5° و175°)');
      return;
    }
    final bb = boundsOf(pts);
    final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
    final dx = c.x - (bb.x0 + bb.x1) / 2, dy = c.y - (bb.y0 + bb.y1) / 2;
    final moved = pts.map((q) => P(rd(q.x + dx), rd(q.y + dy))).toList();
    final noTxt = (v['no'] as String).trim();
    late Plot pl;
    edit(() {
      pl = pr.addPlot(moved, no: noTxt.isEmpty ? null : noTxt);
      sel = {pl.id};
    });
    say('الضلع الرابع (الواجهة) = ${fmtNum(pl.edgeLen(3))} م، المساحة ${fmtNum(pl.area)} م²');
    _warnOverlap({pl.id});
  }

  // ---------------------------------------------------------------- أشجار والإخراج العاجي
  void addTree() {
    final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
    edit(() => sel = {pr.addTree(P(rd(c.x), rd(c.y)), 2.5).id});
    say('أُضيفت شجرة؛ اسحبها لمكانها وغيّر حجمها من مقابض التحجيم');
  }

  /// يختار المقياس المناسب ويوسّط المحتوى على الورقة (مع ترك مكان للوحة الجانبية في النمط العاجي).
  void autoFitPage() {
    final bx = contentBox(pr);
    if (bx == null) {
      say('لا يوجد محتوى لضبط الورقة');
      return;
    }
    final pg = pr.page;
    final panel = (pr.style == 'ivory' && pg.legend) ? kPanelMm + 6 : 0.0;
    final f = fitPage(bx, pg.wMm, pg.hMm, panelMm: panel);
    pr.pushUndo();
    pg.scale = f.scale;
    pg.ox = rd(f.ox);
    pg.oy = rd(f.oy);
    changed();
    fitPaper();
    say('ضُبطت الورقة: المقياس 1:${f.scale.round()}');
  }

  /// معاينة الإخراج بدقة منخفضة (كما سيظهر في PNG/PDF).
  Future<ui.Image> previewImage({double dpi = 90}) async {
    await imgs.ensure(pr);
    return renderSheet(pr, exportPal, imgs, dpi: dpi);
  }

  // ---------------------------------------------------------------- سهام الاتجاهات
  void addCompass() {
    final c = vp.s2w(ui.Offset(canvas.width / 2, canvas.height / 2));
    final span = canvas.width / vp.k;
    final len = rd((span / 12).clamp(2.0, 300.0).toDouble());
    final fs = rd(len / 5);
    edit(() => sel = {pr.addCompass(P(rd(c.x), rd(c.y)), len, fs).id});
    say('أُضيفت سهام الاتجاهات. افتح خصائصها لتغيير الطول وحجم الكتابة والدوران');
  }

  // ---------------------------------------------------------------- تقسيم الأرض
  double _distToPoly(P q, List<P> pts, bool closed) {
    double best = double.infinity;
    final n = pts.length;
    for (int i = 0; i < (closed ? n : n - 1); i++) {
      final a = pts[i], b = pts[(i + 1) % n];
      final dx = b.x - a.x, dy = b.y - a.y;
      final l2 = dx * dx + dy * dy;
      final t = l2 < 1e-12 ? 0.0 : (((q.x - a.x) * dx + (q.y - a.y) * dy) / l2).clamp(0.0, 1.0).toDouble();
      best = m.min(best, q.distTo(P(a.x + dx * t, a.y + dy * t)));
    }
    return best;
  }

  Future<void> subdivideDlg(Plot p) async {
    final n = p.pts.length;
    if (n < 3) return;
    if (!pr.free(p)) return say('القطعة مقفلة');
    final roads = pr.objs.whereType<Road>().toList();
    int longest = 0, near = 0;
    double bl = -1, bd = double.infinity;
    for (int i = 0; i < n; i++) {
      if (p.edgeLen(i) > bl) {
        bl = p.edgeLen(i);
        longest = i;
      }
      final a = p.pts[i], b = p.pts[(i + 1) % n];
      final mid = P((a.x + b.x) / 2, (a.y + b.y) / 2);
      for (final r in roads) {
        final d = _distToPoly(mid, r.pts, r.closed) - r.w / 2;
        if (d < bd) {
          bd = d;
          near = i;
        }
      }
    }
    final front = (roads.isNotEmpty && bd < 25) ? near : longest;
    final v = await ask?.call('تقسيم الأرض (${fmtNum(p.area)} م²)', [
      Fld.choice('front', 'جهة الشارع (الواجهة)', '$front', {
        for (int i = 0; i < n; i++) '$i': '${p.sideName(i)} — ${fmtNum(p.edgeLen(i))} م',
      }),
      Fld.num('area', 'مساحة القطعة المطلوبة (م²)', lastPlotW * lastPlotL),
      Fld.num('w', 'عرض القطعة على الواجهة (م) — 0 = تلقائي', lastPlotW),
      const Fld.num('d', 'عمق القطعة (م) — 0 = يُحسب من العرض والمساحة', 0),
      Fld.choice('mode', 'طريقة توزيع الباقي', 'equal', {
        'equal': 'قطع متساوية تماماً (يُوزَّع الفرق على الكل)',
        'exact': 'المساحة المطلوبة بالضبط والباقي قطعة منفصلة',
      }),
      Fld.text('no', 'رقم أول قطعة', p.no.isEmpty ? pr.nextNo() : p.no),
    ]);
    if (v == null) return;
    final res = subdivideLand(
      p.pts,
      front: int.tryParse(v['front'] as String) ?? front,
      area: v['area'] as double,
      width: v['w'] as double,
      depth: v['d'] as double,
      equal: v['mode'] == 'equal',
    );
    if (res.error != null) return say(res.error!);
    final ids = <int>{};
    edit(() {
      final fill = p.fill, border = p.border, cc = p.circleColor, fs = p.fs;
      final noTxt = (v['no'] as String).trim();
      final made = pr.splitPlot(p.id, () {
        var k = int.tryParse(toAsciiDigits(noTxt)) ?? int.parse(pr.nextNo());
        return [
          for (final poly in res.plots)
            pr.addPlot(poly.map((e) => P(rd(e.x), rd(e.y))).toList(), no: formatLike(k++, noTxt))
              ..fill = fill
              ..border = border
              ..circleColor = cc
              ..fs = fs
        ];
      });
      ids.addAll(made.map((e) => e.id));
      sel = ids;
    });
    say(res.leftover > 0.01
        ? 'قُسّمت إلى ${res.plots.length} قطعة: كل منها ${fmtNum(res.each)} م² والأخيرة ${fmtNum(res.leftover)} م²'
        : 'قُسّمت إلى ${res.plots.length} قطعة، مساحة كل منها ${fmtNum(res.each)} م² بالضبط');
  }

  // ---------------------------------------------------------------- تقسيم قطعة بالرسم
  /// ابدأ: حدّد قطعة واحدة ثم ارسم عليها شكل القطعة المطلوبة تقريباً.
  void startSplit() {
    final ps = selObjs.whereType<Plot>().toList();
    if (ps.length != 1) return say('حدد قطعة واحدة لتقسيمها');
    if (!pr.free(ps.first)) return say('القطعة مقفلة');
    splitTarget = ps.first.id;
    tool = 'split';
    draft = [];
    cursor = null;
    snapMark = null;
    say('ارسم شكل القطعة المطلوبة داخل الأرض بنقاطك (3 فأكثر) وابدأ من حد الأرض، ثم اضغط ✓');
    notifyListeners();
  }

  Future<void> _splitDlg(List<P> sk) async {
    Plot? found;
    for (final o in pr.objs) {
      if (o is Plot && o.id == splitTarget) found = o;
    }
    if (found == null) {
      say('القطعة المراد تقسيمها لم تعد موجودة');
      setTool('select');
      return;
    }
    final plot = found;
    final n = sk.length;
    final a0 = double.parse(polyArea(sk).toStringAsFixed(2));
    String sideLbl(int i) => 'من نقطة ${i + 1} إلى ${(i + 1) % n + 1} — ${fmtNum(sk[i].distTo(sk[(i + 1) % n]))} م';
    final sides = <String, String>{'-1': 'بدون', for (int i = 0; i < n; i++) '$i': sideLbl(i)};
    final v = await ask?.call('تقسيم بالرسم (الأرض ${fmtNum(plot.area)} م²)', [
      Fld.num('area', 'مساحة القطعة المطلوبة (م²)', a0),
      Fld.choice('s1', 'ضلع معلوم الطول (1)', '0', sides),
      Fld.num('l1', 'طوله (م) — 0 = تجاهل هذا الضلع', double.parse(sk[0].distTo(sk[1]).toStringAsFixed(2))),
      Fld.choice('s2', 'ضلع معلوم الطول (2) — اختياري', '-1', sides),
      const Fld.num('l2', 'طوله (م)', 0),
      const Fld.choice('anchor', 'عند تغيير طول الضلع الأول يثبت', 'start', {
        'start': 'أول الضلع (النقطة الأولى منه)',
        'end': 'آخر الضلع (النقطة الثانية منه)',
        'mid': 'منتصف الضلع (يتمدد للطرفين)',
      }),
      Fld.text('no', 'رقم القطعة الجديدة', pr.nextNo()),
    ]);
    if (v == null) return;
    final res = splitByDrawing(
      plot.pts,
      sk,
      area: v['area'] as double,
      side1: (v['l1'] as double) > 0 ? (int.tryParse(v['s1'] as String) ?? -1) : -1,
      len1: v['l1'] as double,
      side2: (v['l2'] as double) > 0 ? (int.tryParse(v['s2'] as String) ?? -1) : -1,
      len2: v['l2'] as double,
      anchor: v['anchor'] as String,
    );
    if (res.error != null) return say(res.error!);
    final ids = <int>{};
    edit(() {
      final fill = plot.fill, border = plot.border, cc = plot.circleColor, fs = plot.fs, plain = plot.plain, oldNo = plot.no;
      Plot mk(List<P> poly, String no) => pr.addPlot(poly.map((e) => P(rd(e.x), rd(e.y))).toList(), no: no)
        ..fill = fill
        ..border = border
        ..circleColor = cc
        ..fs = fs
        ..plain = plain;
      final noTxt = (v['no'] as String).trim();
      pr.splitPlot(plot.id, () {
        final piece = mk(res.piece, noTxt.isEmpty ? pr.nextNo() : noTxt);
        ids.add(piece.id);
        var first = true;
        return [
          piece,
          for (final r in res.rest) mk(r, () {
            final no = first ? oldNo : pr.nextNo();
            first = false;
            return no;
          }())
        ];
      });
      sel = ids;
    });
    draft = [];
    splitTarget = null;
    tool = 'select';
    final sidesTxt = [for (int i = 0; i < res.piece.length; i++) fmtNum(res.piece[i].distTo(res.piece[(i + 1) % res.piece.length]))].join(' • ');
    final restTxt = res.rest.isEmpty ? 'لا باقٍ' : res.rest.map((r) => '${fmtNum(polyArea(r))} م²').join(' + ');
    say('القطعة الجديدة ${fmtNum(polyArea(res.piece))} م²، أضلاعها: $sidesTxt م — الباقي: $restTxt');
    notifyListeners();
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
      pr.objs.remove(o); // تبقى بيانات الصورة كي يعيدها «تراجع»
      imgEdit = null;
    });
  }

  // ---------------------------------------------------------------- مشروع / ملفات
  /// نفّذ تبديل مشروع واحداً في كل مرة، بعد حفظ الحالي.
  Future<void> _switch(Future<void> Function(ProjectStore st) fn) async {
    final st = store;
    if (st == null) return say('تعذر الوصول إلى مساحة الحفظ');
    if (_switching) return;
    _switching = true;
    try {
      await flush();
      if (_dirty) {
        say('تعذر حفظ المشروع الحالي، لم يتم التبديل');
      } else {
        await fn(st);
      }
    } catch (_) {
      say('تعذر تنفيذ العملية');
    } finally {
      _switching = false;
      notifyListeners();
    }
  }

  Future<void> newProject() => _switch((st) async {
        await _createProject();
        fitPaper();
        say('${pr.name} جاهز');
      });

  Future<void> openProject(String id) async {
    if (id == curId) return;
    await _switch((st) async {
      final p = await st.read(id);
      if (p == null) return say('ملف المشروع تالف');
      await _adopt(p, id);
      fitContent();
    });
  }

  Future<void> deleteProject(String id) => _switch((st) async {
        await st.delete(id);
        if (id != curId) return;
        for (final e in st.items) {
          final p = await st.read(e.id);
          if (p == null) continue;
          await _adopt(p, e.id);
          fitContent();
          return;
        }
        await _createProject();
        fitPaper();
      });

  Future<void> renameProject(String id) async {
    final st = store;
    final old = st?.info(id);
    if (st == null || old == null) return;
    final v = await ask?.call('اسم المشروع', [Fld.text('n', 'الاسم', old.name)]);
    if (v == null) return;
    final n = (v['n'] as String).trim();
    if (n.isEmpty || n == old.name) return;
    await _switch((st) async {
      final name = st.uniqueName(n, except: id);
      if (id == curId) {
        pr.name = name;
        changed();
        await flush();
      } else {
        final p = await st.read(id);
        if (p == null) return say('ملف المشروع تالف');
        p.name = name;
        await st.write(id, p.encode(), name: name, plots: p.plots.length);
      }
    });
  }

  /// فتح ملف خارجي يضيفه مشروعاً جديداً ولا يستبدل الحالي.
  Future<void> openFile() async {
    final f = await IoService.pick();
    if (f == null) return;
    final Project p;
    try {
      p = importProject(utf8.decode(f.bytes));
    } catch (_) {
      return say('ملف غير صالح');
    }
    await _switch((st) async {
      if (p.name.trim().isEmpty || p.name == 'مخطط جديد') p.name = st.nextName();
      p.name = st.uniqueName(p.name);
      final id = st.newId();
      await st.write(id, p.encode(), name: p.name, plots: p.plots.length);
      await _adopt(p, id);
      fitPaper();
      say('تم فتح ${f.name}');
    });
  }

  String get safeName {
    final n = pr.name.replaceAll(RegExp(r'[^\p{L}\p{N} ._-]', unicode: true), '').trim();
    return n.isEmpty ? 'مخطط' : n;
  }

  Future<void> saveProject() async {
    final p = await IoService.save('$safeName.lmap', utf8Bytes(pr.encode()));
    say(p == null ? 'أُلغي الحفظ' : 'تم الحفظ في الهاتف');
  }

  bool busy = false;

  Future<void> export(String kind) async {
    if (busy) return;
    double dpi = 300;
    if (kind == 'pdf' || kind == 'png') {
      final v = await ask?.call(kind == 'pdf' ? 'جودة ملف PDF' : 'جودة الصورة', [
        const Fld.choice('q', 'الدقة', 'mid', {
          'max': 'أعلى جودة (600 dpi) — أبطأ وأكبر حجماً',
          'hi': 'عالية جداً (450 dpi)',
          'mid': 'عالية (300 dpi) — مناسبة للطباعة',
          'low': 'عادية (150 dpi) — سريعة وصغيرة',
        }),
      ]);
      if (v == null) return;
      dpi = const {'max': 600.0, 'hi': 450.0, 'mid': 300.0, 'low': 150.0}[v['q']] ?? 300;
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
