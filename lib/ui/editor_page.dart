// صفحة المحرر: لوحة الرسم + شريط الأدوات + شريط التحديد + لوحة الإزاحة.
import 'dart:math' as m;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../core/geom.dart';
import '../core/model.dart';
import '../render/scene.dart';
import 'app_state.dart';
import 'dialogs.dart';
import 'sheets.dart';

class ScenePainter extends CustomPainter {
  final AppState a;
  ScenePainter(this.a) : super(repaint: a);

  @override
  void paint(Canvas c, Size size) {
    final so = SceneOpts(a.pal, sel: a.sel, imgEdit: a.imgEdit, paper: true, grid: true, ivory: a.pr.style == 'ivory' && !a.pr.printBW);
    drawScene(c, size, a.pr, a.vp, so, a.imgs);
    final pal = a.pal;
    final v = a.vp;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = pal.accent
      ..strokeWidth = 2;
    final fillP = Paint()..color = pal.accent;
    if (a.draft.isNotEmpty) {
      final pts = a.draft.map(v.w2s).toList();
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      c.drawPath(path, line);
      for (final p in pts) {
        c.drawCircle(p, 5, fillP);
      }
      if (a.tool == 'split') {
        if (pts.length >= 3) {
          c.drawLine(pts.last, pts.first, Paint()..color = pal.accent.withValues(alpha: .5)..strokeWidth = 1.5);
        }
        for (int i = 0; i < pts.length; i++) {
          final tp = TextPainter(
            text: TextSpan(text: '${i + 1}', style: TextStyle(color: pal.accent, fontSize: 13, fontWeight: FontWeight.bold)),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(c, pts[i] + const Offset(7, -18));
        }
      }
      if (a.tool == 'road' && a.draft.length >= 2) {
        c.drawPath(path, Paint()..style = PaintingStyle.stroke..color = pal.accent.withValues(alpha: .18)..strokeWidth = 12 * v.k..strokeCap = StrokeCap.butt);
      }
    }
    if (a.snapMark != null) {
      final s = v.w2s(a.snapMark!);
      c.drawRect(Rect.fromCenter(center: s, width: 14, height: 14), Paint()..style = PaintingStyle.stroke..color = pal.warn..strokeWidth = 2);
    }
    if (a.boxSel != null) {
      final b = a.boxSel!;
      final r = Rect.fromPoints(v.w2s(P(b.x0, b.y0)), v.w2s(P(b.x1, b.y1)));
      c.drawRect(r, Paint()..color = pal.accent.withValues(alpha: .12));
      c.drawRect(r, line..strokeWidth = 1.2);
    }
  }

  @override
  bool shouldRepaint(covariant ScenePainter old) => true;
}

class EditorPage extends StatefulWidget {
  final AppState app;
  const EditorPage(this.app, {super.key});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  AppState get a => widget.app;
  final Map<int, Offset> _ptr = {};
  Offset _start = Offset.zero;
  bool _moved = false;
  String? _kind;
  bool _pinch = false;
  double _pd = 0;
  Offset _pc = Offset.zero;
  Size _lastSize = Size.zero;

  @override
  void initState() {
    super.initState();
    a.ask = (t, f) => askForm(context, t, f);
    a.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    a.removeListener(_rebuild);
    super.dispose();
  }

  // ------------------------------------------------------------ الإيماءات
  void _down(PointerDownEvent e) {
    _ptr[e.pointer] = e.localPosition;
    if (_ptr.length == 1) {
      _start = e.localPosition;
      _moved = false;
      _kind = null;
      _pinch = false;
    } else if (_ptr.length == 2) {
      if (_kind != null && _kind != 'pan' && _kind != 'box') a.dragEnd(_kind!);
      if (_kind == 'box') a.boxEnd();
      _kind = null;
      _pinch = true;
      final p = _ptr.values.toList();
      _pd = (p[0] - p[1]).distance;
      _pc = (p[0] + p[1]) / 2;
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_ptr.containsKey(e.pointer)) return;
    final prev = _ptr[e.pointer]!;
    _ptr[e.pointer] = e.localPosition;
    if (_pinch && _ptr.length >= 2) {
      final p = _ptr.values.take(2).toList();
      final d = (p[0] - p[1]).distance, c = (p[0] + p[1]) / 2;
      if (_pd > 0 && d > 0) a.zoomAt(c, d / _pd);
      a.panBy(c - _pc);
      _pd = d;
      _pc = c;
      return;
    }
    if (_ptr.length != 1) return;
    final pos = e.localPosition;
    if (!_moved && (pos - _start).distance > 9) {
      _moved = true;
      final k0 = a.tool == 'box' && a.imgEdit == null ? a.dragKind(_start) : '';
      if (a.tool == 'box' && a.imgEdit == null && k0 != 'move' && k0 != 'scale' && k0 != 'rotate' && k0 != 'vertex') {
        _kind = 'box';
        a.boxStart(_start);
      } else {
        var k = a.dragKind(_start);
        if (k == 'img' && !a.imgTouch(_start)) k = 'pan';
        _kind = k;
        if (k != 'pan') a.dragBegin(k, _start);
      }
    }
    if (!_moved) return;
    switch (_kind) {
      case 'pan':
        a.panBy(pos - prev);
        break;
      case 'box':
        a.boxMove(pos);
        break;
      case null:
        break;
      default:
        a.dragUpdate(_kind!, pos);
    }
  }

  void _up(PointerUpEvent e) {
    final wasPinch = _pinch;
    _ptr.remove(e.pointer);
    if (wasPinch) {
      if (_ptr.isEmpty) _pinch = false;
      return;
    }
    if (!_moved) {
      a.onTap(e.localPosition);
    } else if (_kind == 'box') {
      a.boxEnd();
    } else if (_kind != null && _kind != 'pan') {
      a.dragEnd(_kind!);
    }
    _kind = null;
  }

  void _cancel(PointerCancelEvent e) {
    _ptr.remove(e.pointer);
    if (_kind != null && _kind != 'pan' && _kind != 'box') a.dragEnd(_kind!);
    _kind = null;
    if (_ptr.isEmpty) _pinch = false;
  }

  void _signal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) a.zoomAt(e.localPosition, m.exp(-e.scrollDelta.dy / 300));
  }

  // ------------------------------------------------------------ البناء
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: a.pal.ws,
      body: SafeArea(
        child: Column(children: [
          _topBar(cs),
          Expanded(
            child: LayoutBuilder(builder: (ctx, bc) {
              final size = Size(bc.maxWidth, bc.maxHeight);
              if (size != _lastSize) {
                _lastSize = size;
                WidgetsBinding.instance.addPostFrameCallback((_) => a.setCanvas(size));
              }
              return ClipRect(
                child: Stack(children: [
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _down,
                      onPointerMove: _move,
                      onPointerUp: _up,
                      onPointerCancel: _cancel,
                      onPointerSignal: _signal,
                      child: CustomPaint(painter: ScenePainter(a), size: Size.infinite),
                    ),
                  ),
                  if (a.sel.isNotEmpty && a.padOn && a.imgEdit == null) _NudgePad(a, size),
                  Positioned(left: 8, top: 8, child: _status()),
                  if (a.toast != null)
                    Positioned(
                      left: 16,
                      right: 16,
                      top: 12,
                      child: Center(
                        child: Material(
                          color: const Color(0xE6202B36),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), child: Text(a.toast!, style: const TextStyle(color: Colors.white))),
                        ),
                      ),
                    ),
                  Positioned(left: 0, right: 0, bottom: 8, child: _contextBar(cs)),
                ]),
              );
            }),
          ),
          _dock(cs),
        ]),
      ),
    );
  }

  Widget _status() {
    final t = a.saveState == 'ok' ? '✓ محفوظ' : a.saveState == 'wait' ? '… يحفظ' : '⚠ تعذر الحفظ';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: a.pal.paper.withValues(alpha: .85), borderRadius: BorderRadius.circular(8)),
      child: Text('$t  •  1:${a.pr.page.scale.round()}', style: TextStyle(fontSize: 11, color: a.pal.text)),
    );
  }

  Widget _topBar(ColorScheme cs) {
    return Material(
      color: cs.surface,
      elevation: 1,
      child: SizedBox(
        height: 48,
        child: Row(children: [
          IconButton(tooltip: 'القائمة', icon: const Icon(Icons.menu), onPressed: () => showMainMenu(context, a)),
          Expanded(
            child: InkWell(
              onTap: () => showProjects(context, a),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Flexible(child: Text(a.pr.name, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
                  const Icon(Icons.arrow_drop_down, size: 20),
                ]),
              ),
            ),
          ),
          IconButton(tooltip: 'المغناطيس', icon: Icon(Icons.control_camera, color: a.snapS.enabled ? cs.primary : cs.outline), onPressed: () => a.setOpt(() => a.snapS.enabled = !a.snapS.enabled)),
          IconButton(tooltip: 'تراجع', icon: const Icon(Icons.undo), onPressed: a.pr.canUndo ? a.undo : null),
          IconButton(tooltip: 'إعادة', icon: const Icon(Icons.redo), onPressed: a.pr.canRedo ? a.redo : null),
          IconButton(tooltip: 'ملاءمة', icon: const Icon(Icons.fit_screen), onPressed: a.fitContent),
          IconButton(
              tooltip: 'الطبقات',
              icon: Badge(isLabelVisible: a.lockedCount > 0, label: Text('${a.lockedCount}'), child: const Icon(Icons.layers_outlined)),
              onPressed: () => showLayers(context, a)),
        ]),
      ),
    );
  }

  Widget _dock(ColorScheme cs) {
    Widget t(String id, IconData ic) {
      final on = a.tool == id;
      return InkWell(
        onTap: () => a.setTool(id),
        child: Container(
          width: 66,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: on ? cs.primaryContainer : null, borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(ic, size: 22, color: on ? cs.onPrimaryContainer : cs.onSurfaceVariant),
            const SizedBox(height: 2),
            Text(kToolNames[id]!.split(' ').first, style: TextStyle(fontSize: 10, color: on ? cs.onPrimaryContainer : cs.onSurfaceVariant)),
          ]),
        ),
      );
    }

    Widget act(IconData ic, String label, VoidCallback f) => InkWell(
          onTap: f,
          child: Container(
            width: 66,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(ic, size: 22, color: cs.primary),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(fontSize: 10, color: cs.primary, fontWeight: FontWeight.bold)),
            ]),
          ),
        );

    return Material(
      color: cs.surface,
      elevation: 6,
      child: SizedBox(
        height: 60,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), children: [
          act(Icons.add_box_outlined, 'قطعة', a.addPlotDlg),
          t('box', Icons.highlight_alt),
          t('poly', Icons.pentagon_outlined),
          t('road', Icons.edit_road),
          t('line', Icons.timeline),
          t('circle', Icons.circle_outlined),
          t('dim', Icons.straighten),
          t('text', Icons.text_fields),
          t('measure', Icons.square_foot),
          InkWell(
            onTap: () => showMoreTools(context, a),
            child: Container(
              width: 66,
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.apps, size: 22, color: cs.onSurfaceVariant),
                const SizedBox(height: 2),
                Text('المزيد', style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _contextBar(ColorScheme cs) {
    if (a.imgEdit != null) return _imgBar(cs);
    if (a.draft.isNotEmpty || (a.tool == 'poly' || a.tool == 'road' || a.tool == 'line') && a.draft.isNotEmpty) return _draftBar(cs);
    if (a.sel.isNotEmpty) return _selBar(cs);
    if (a.tool != 'select') {
      return Center(child: _pill(Row(mainAxisSize: MainAxisSize.min, children: [Text(kToolNames[a.tool] ?? ''), const SizedBox(width: 8), InkWell(onTap: () => a.setTool('select'), child: const Icon(Icons.close, size: 18))]), cs));
    }
    return const SizedBox.shrink();
  }

  Widget _pill(Widget child, ColorScheme cs) => Material(
        color: cs.inverseSurface,
        borderRadius: BorderRadius.circular(20),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: DefaultTextStyle(style: TextStyle(color: cs.onInverseSurface), child: IconTheme(data: IconThemeData(color: cs.onInverseSurface), child: child))),
      );

  Widget _draftBar(ColorScheme cs) {
    final canFinish = ((a.tool == 'poly' || a.tool == 'split') && a.draft.length >= 3) || ((a.tool == 'road' || a.tool == 'line') && a.draft.length >= 2);
    return Center(
      child: _pill(
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${a.draft.length} نقاط'),
            const SizedBox(width: 6),
            IconButton(visualDensity: VisualDensity.compact, onPressed: a.undoDraftPoint, icon: const Icon(Icons.backspace_outlined, size: 20)),
            if (canFinish) IconButton(visualDensity: VisualDensity.compact, onPressed: a.finishDraft, icon: const Icon(Icons.check_circle, color: Color(0xFF4ADE80))),
            IconButton(visualDensity: VisualDensity.compact, onPressed: a.cancelDraft, icon: const Icon(Icons.close)),
          ]),
          cs),
    );
  }

  Widget _selBar(ColorScheme cs) {
    Widget b(IconData ic, String l, VoidCallback f, {Color? c}) => InkWell(
          onTap: f,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(ic, size: 21, color: c ?? cs.onSurface), Text(l, style: TextStyle(fontSize: 10, color: c ?? cs.onSurface))]),
          ),
        );
    final hasPlots = a.selObjs.any((o) => o is Plot);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: cs.surface,
        elevation: 4,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 54,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('${a.sel.length}', style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)))),
            b(Icons.rotate_90_degrees_ccw, '90°', a.rot90),
            b(Icons.open_with, 'أسهم', a.togglePad),
            b(Icons.tune, 'خصائص', () => showProps(context, a)),
            if (hasPlots) b(Icons.border_outer, 'رصيف', a.sidewalkDlg),
            if (hasPlots) b(Icons.add_road, 'شارع حول', a.roadAroundDlg),
            if (hasPlots) b(Icons.south_west, 'شارع جهة', () => a.setTool('side')),
            if (hasPlots) b(Icons.select_all, 'البلوك', a.selectBlockOfSel),
            if (a.sel.length == 1 && a.selObjs.first is Plot) b(Icons.rounded_corner, 'زاوية', () => a.setTool('corner')),
            if (a.sel.length == 1 && a.selObjs.first is Plot) b(Icons.content_cut, 'تقسيم', a.startSplit),
            b(Icons.content_copy, 'نسخ', a.duplicate),
            b(Icons.copy_all, 'نسخ متعدد', a.copyTo),
            b(Icons.threesixty, 'تدوير', a.rotateCustom),
            if (a.sel.length >= 2) b(Icons.align_horizontal_left, 'محاذاة', a.alignDlg),
            b(Icons.playlist_add_check, 'متعدد', () => a.setOpt(() => a.multi = !a.multi), c: a.multi ? cs.primary : null),
            b(Icons.flip, 'مرآة', a.mirrorH),
            b(Icons.straighten, 'أبعاد', a.autoDims),
            b(Icons.lock_outline, 'قفل', () => a.lockSel(true)),
            b(Icons.delete_outline, 'حذف', a.deleteSel, c: const Color(0xFFC2413B)),
          ]),
        ),
      ),
    );
  }

  Widget _imgBar(ColorScheme cs) {
    Widget b(IconData ic, String l, VoidCallback f) => InkWell(
          onTap: f,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(ic, size: 20), Text(l, style: const TextStyle(fontSize: 10))])),
        );
    final o = a.imgObj;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: cs.surface,
        elevation: 4,
        borderRadius: BorderRadius.circular(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 54,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              b(Icons.add, 'تكبير', () => a.imgScale(1.1)),
              b(Icons.remove, 'تصغير', () => a.imgScale(1 / 1.1)),
              b(Icons.rotate_90_degrees_ccw, '90°', a.imgRot90),
              b(Icons.rotate_left, '-1°', () => a.imgTilt(-1)),
              b(Icons.rotate_right, '+1°', () => a.imgTilt(1)),
              b(Icons.fit_screen, 'ملاءمة', a.imgFit),
              b(Icons.square_foot, 'معايرة', () => a.setTool('calibrate')),
              b(Icons.delete_outline, 'حذف', a.imgRemove),
              Padding(padding: const EdgeInsets.all(6), child: FilledButton(onPressed: a.imgDone, child: const Text('✓ تم'))),
            ]),
          ),
          if (o != null)
            Row(children: [
              const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('الشفافية', style: TextStyle(fontSize: 11))),
              Expanded(child: Slider(value: o.opacity.clamp(.1, 1.0), min: .1, max: 1, onChanged: a.imgOpacity)),
            ]),
        ]),
      ),
    );
  }
}

/// لوحة أسهم الإزاحة: قابلة للسحب، وفي الوسط زر إلغاء التحديد.
class _NudgePad extends StatelessWidget {
  final AppState a;
  final Size area;
  const _NudgePad(this.a, this.area);
  static const _w = 150.0, _h = 150.0;

  @override
  Widget build(BuildContext context) {
    final pos = a.padPos ?? Offset(area.width - _w - 10, area.height - _h - 90);
    final cs = Theme.of(context).colorScheme;
    Widget key(IconData ic, double dx, double dy) => _Rep(
          onFire: () => a.nudge(dx * a.padStep, dy * a.padStep),
          child: Container(
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: cs.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: cs.outlineVariant)),
            child: Icon(ic, size: 22),
          ),
        );
    return Positioned(
      left: pos.dx.clamp(0.0, m.max(0.0, area.width - _w)).toDouble(),
      top: pos.dy.clamp(0.0, m.max(0.0, area.height - _h)).toDouble(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Opacity(
          opacity: .94,
          child: Container(
            width: _w,
            height: _h + 26,
            decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: .92), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black26)]),
            child: Column(children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) {
                  a.padPos = (a.padPos ?? pos) + d.delta;
                  a.refresh();
                },
                child: SizedBox(
                  height: 26,
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.drag_indicator, size: 16)),
                    InkWell(
                      onTap: () {
                        const steps = [.05, .1, .25, .5, 1.0, 2.0, 5.0];
                        final i = steps.indexWhere((s) => (s - a.padStep).abs() < 1e-9);
                        a.padStep = steps[(i + 1) % steps.length];
                        a.refresh();
                      },
                      child: Text('${fmtNum(a.padStep)} م', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    InkWell(onTap: a.togglePad, child: const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.keyboard_arrow_down, size: 18))),
                  ]),
                ),
              ),
              Expanded(
                child: GridView.count(
                  crossAxisCount: 3,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(4),
                  children: [
                    const SizedBox(),
                    key(Icons.keyboard_arrow_up, 0, -1),
                    const SizedBox(),
                    key(Icons.keyboard_arrow_left, -1, 0),
                    InkWell(
                      onTap: a.clearSel,
                      child: Container(
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(10)),
                        child: Icon(Icons.close, color: cs.onErrorContainer),
                      ),
                    ),
                    key(Icons.keyboard_arrow_right, 1, 0),
                    const SizedBox(),
                    key(Icons.keyboard_arrow_down, 0, 1),
                    const SizedBox(),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// زر يكرر الفعل عند الضغط المطوّل.
class _Rep extends StatefulWidget {
  final VoidCallback onFire;
  final Widget child;
  const _Rep({required this.onFire, required this.child});
  @override
  State<_Rep> createState() => _RepState();
}

class _RepState extends State<_Rep> {
  bool _down = false;
  int _gen = 0;

  Future<void> _loop(int g) async {
    await Future.delayed(const Duration(milliseconds: 380));
    while (_down && g == _gen && mounted) {
      widget.onFire();
      await Future.delayed(const Duration(milliseconds: 90));
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) {
          _down = true;
          _gen++;
          widget.onFire();
          _loop(_gen);
        },
        onPointerUp: (_) => _down = false,
        onPointerCancel: (_) => _down = false,
        child: widget.child,
      );
}
