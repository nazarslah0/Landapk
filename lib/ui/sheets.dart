// الأوراق السفلية: القائمة، الأدوات الإضافية، الطبقات، الخصائص، إعدادات الصفحة واللوحة.
import 'package:flutter/material.dart';
import '../core/geom.dart';
import '../core/sides.dart';
import '../core/model.dart';
import '../core/numbers.dart';
import '../core/project.dart';
import '../render/palette.dart';
import 'app_state.dart';
import 'dialogs.dart';

Future<T?> _sheet<T>(BuildContext c, WidgetBuilder b, {bool full = false}) =>
    showModalBottomSheet<T>(context: c, isScrollControlled: true, showDragHandle: true, useSafeArea: true, builder: b);

Widget _item(BuildContext c, IconData ic, String t, VoidCallback f, {String? sub}) => ListTile(
      leading: Icon(ic),
      title: Text(t),
      subtitle: sub == null ? null : Text(sub),
      onTap: () {
        Navigator.pop(c);
        f();
      },
    );

// ------------------------------------------------------------------ القائمة الرئيسية
void showMainMenu(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListView(shrinkWrap: true, children: [
            _item(c, Icons.folder_copy_outlined, 'مشاريعي', () => showProjects(context, a), sub: 'المفتوح: ${a.pr.name}'),
            _item(c, Icons.note_add_outlined, 'مشروع جديد', a.newProject),
            _item(c, Icons.folder_open, 'فتح ملف .lmap', a.openFile),
            _item(c, Icons.save_alt, 'حفظ المشروع في الهاتف', a.saveProject),
            const Divider(),
            _item(c, Icons.picture_as_pdf_outlined, 'تصدير PDF', () => a.export('pdf'), sub: 'يُحفظ مباشرة في الهاتف'),
            _item(c, Icons.image_outlined, 'تصدير صورة PNG', () => a.export('png')),
            _item(c, Icons.polyline_outlined, 'تصدير SVG (متجهي — أعلى جودة)', () => a.export('svg'), sub: 'يُفتح في المتصفح وIllustrator وInkscape'),
            _item(c, Icons.architecture, 'تصدير DXF (AutoCAD)', () => a.export('dxf')),
            _item(c, Icons.table_chart_outlined, 'جدول القطع CSV', () => a.export('csv')),
            const Divider(),
            _item(c, Icons.analytics_outlined, 'إحصائيات المخطط', () => showStats(context, a)),
            _item(c, Icons.description_outlined, 'إعدادات الصفحة والمخطط', () => showPageSettings(context, a)),
            _item(c, Icons.palette_outlined, 'الألوان', () => showPalette(context, a)),
            SwitchListTile(secondary: const Icon(Icons.dark_mode_outlined), title: const Text('الوضع الداكن'), value: a.dark, onChanged: (_) {
              a.toggleDark();
              Navigator.pop(c);
            }),
          ]));
}

// ------------------------------------------------------------------ مشاريعي
void showProjects(BuildContext context, AppState a) {
  String date(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  a.flush();
  _sheet(
      context,
      (c) => ListenableBuilder(
            listenable: a,
            builder: (c, _) => ListView(shrinkWrap: true, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(child: Text('مشاريعي', style: Theme.of(c).textTheme.titleMedium)),
                  FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.pop(c);
                        a.newProject();
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('مشروع جديد')),
                ]),
              ),
              for (final e in [...?a.store?.items])
                ListTile(
                  selected: e.id == a.curId,
                  leading: Icon(e.id == a.curId ? Icons.check_circle : Icons.description_outlined),
                  title: Text(e.name),
                  subtitle: Text('${e.plots} قطعة • ${date(e.updated)}'),
                  onTap: () {
                    Navigator.pop(c);
                    a.openProject(e.id);
                  },
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'تغيير الاسم', icon: const Icon(Icons.edit_outlined), onPressed: () => a.renameProject(e.id)),
                    IconButton(
                        tooltip: 'حذف',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (await confirm(c, 'حذف المشروع', 'سيُحذف «${e.name}» نهائياً ولا يمكن التراجع.', ok: 'حذف')) a.deleteProject(e.id);
                        }),
                  ]),
                ),
              const SizedBox(height: 12),
            ]),
          ));
}

// ------------------------------------------------------------------ أدوات إضافية
void showMoreTools(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListView(shrinkWrap: true, children: [
            _item(c, Icons.grid_view, 'مولّد قطع (شبكة)', a.gridDlg),
            _item(c, Icons.pin_outlined, 'ترقيم القطع تلقائياً', a.renumber),
            _item(c, Icons.change_history, 'قطعة بثلاثة أضلاع (يُحسب الرابع)', a.threeSidesDlg, sub: 'أدخل ثلاثة أطوال مع الزاويتين، فتُبنى القطعة وتُحسب الواجهة المائلة'),
            _item(c, Icons.park, 'شجرة', a.addTree, sub: 'للإخراج العاجي؛ الأشجار على الأرصفة تُضاف تلقائياً من إعدادات المخطط'),
            _item(c, Icons.explore, 'سهام الاتجاهات (شمال/جنوب/شرق/غرب)', a.addCompass, sub: 'ضغطة واحدة؛ الطول وحجم الكتابة والدوران من الخصائص'),
            _item(c, Icons.link, a.pr.linkDims ? 'ربط الأبعاد بالرسم: مفعّل' : 'ربط الأبعاد بالرسم: معطّل', a.toggleLinkDims, sub: 'عند التفعيل تتبع الأبعاد المعروضة التحجيم، وتعديل الأضلاع من الخصائص يغيّر الشكل فعلياً'),
            _item(c, Icons.add_photo_alternate_outlined, 'إضافة صورة مرجعية', a.addImageFromPicker),
            _item(c, Icons.open_with, 'تحرير الصورة المرجعية', a.imgEditExisting),
            _item(c, Icons.square_foot, 'معايرة الصورة (مسافتان معروفتان)', () => a.setTool('calibrate')),
            _item(c, Icons.select_all, 'تحديد الكل', a.selectAll),
            _item(c, Icons.lock_open, 'فتح كل الطبقات والأقفال', a.unlockAll),
            _item(c, Icons.open_with, 'إظهار/إخفاء أسهم الإزاحة', a.togglePad),
            SwitchListTile(secondary: const Icon(Icons.checklist), title: const Text('تحديد متعدد'), value: a.multi, onChanged: (v) {
              a.multi = v;
              a.refresh();
              Navigator.pop(c);
            }),
          ]));
}

// ------------------------------------------------------------------ الطبقات
void showLayers(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListenableBuilder(
            listenable: a,
            builder: (c, _) => ListView(shrinkWrap: true, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(child: Text('الطبقات', style: Theme.of(c).textTheme.titleMedium)),
                  FilledButton.tonalIcon(onPressed: a.unlockAll, icon: const Icon(Icons.lock_open, size: 18), label: const Text('فتح الكل')),
                ]),
              ),
              for (final l in a.pr.layers)
                ListTile(
                  leading: Container(width: 14, height: 14, decoration: BoxDecoration(color: Color(l.color), shape: BoxShape.circle)),
                  title: Text(l.ar),
                  subtitle: Text('${a.pr.objs.where((o) => o.layer == l.name).length} عنصر'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: Icon(l.visible ? Icons.visibility : Icons.visibility_off), onPressed: () => a.toggleLayer(l, visible: !l.visible)),
                    IconButton(icon: Icon(l.locked ? Icons.lock : Icons.lock_open, color: l.locked ? Theme.of(c).colorScheme.error : null), onPressed: () => a.toggleLayer(l, locked: !l.locked)),
                  ]),
                ),
              const SizedBox(height: 12),
            ]),
          ));
}

// ------------------------------------------------------------------ الخصائص
void showProps(BuildContext context, AppState a) {
  final objs = a.selObjs;
  if (objs.isEmpty) return;
  if (objs.length == 1 && objs.first is Plot) {
    _plotProps(context, a, objs.first as Plot);
  } else if (objs.length == 1 && objs.first is Road) {
    final r = objs.first as Road;
    _sheet(
        context,
        (c) => ListView(shrinkWrap: true, children: [
              ListTile(title: Text(r.name.isEmpty ? 'شارع' : r.name)),
              _item(c, Icons.tune, 'خصائص الشارع (العرض، الاسم، الخط الوسطي)', () => _roadProps(context, a, r)),
              ..._colorItems(c, context, a),
            ]));
  } else if (objs.length == 1 && objs.first is TextObj) {
    _textProps(context, a, objs.first as TextObj);
  } else if (objs.length == 1 && objs.first is Compass) {
    final k = objs.first as Compass;
    _sheet(
        context,
        (c) => ListView(shrinkWrap: true, children: [
              const ListTile(title: Text('سهام الاتجاهات')),
              _item(c, Icons.tune, 'الطول وحجم الكتابة والدوران', () => _compassProps(context, a, k)),
              ..._colorItems(c, context, a),
            ]));
  } else {
    _multiProps(context, a);
  }
}

/// ألوان التحديد: تعبئة القطع، دائرتها، حدودها، رصيف بلوكاتها، وألوان الشوارع المحددة.
List<Widget> _colorItems(BuildContext c, BuildContext context, AppState a) {
  final plots = a.selObjs.whereType<Plot>().toList();
  final roads = a.selObjs.whereType<Road>().toList();
  final comps = a.selObjs.whereType<Compass>().toList();
  final ids = plots.map((e) => e.id).toSet();
  final blocks = a.pr.blocks.where((b) => b.ids.any(ids.contains)).toList();
  Future<void> pick(int? cur, void Function(int?) apply) async {
    final col = await pickColor(context, current: cur);
    if (col == null) return;
    a.edit(() => apply(col == -1 ? null : col));
  }

  return [
    if (plots.isNotEmpty) ...[
      _item(c, Icons.format_color_fill, 'لون التعبئة', () => pick(plots.first.fill, (v) {
            for (final o in plots) {
              o.fill = v;
            }
          })),
      _item(c, Icons.radio_button_unchecked, 'لون الدائرة', () => pick(plots.first.circleColor, (v) {
            for (final o in plots) {
              o.circleColor = v;
            }
          })),
      _item(c, Icons.border_color, 'لون الحدود', () => pick(plots.first.border, (v) {
            for (final o in plots) {
              o.border = v;
            }
          })),
    ],
    if (blocks.isNotEmpty)
      _item(c, Icons.border_outer, 'لون الرصيف', () => pick(blocks.first.color, (v) {
            for (final b in blocks) {
              b.color = v;
            }
          })),
    if (comps.isNotEmpty)
      _item(c, Icons.palette_outlined, 'لون السهام', () => pick(comps.first.color, (v) {
            for (final k in comps) {
              k.color = v;
            }
          })),
    if (roads.isNotEmpty)
      _item(c, Icons.edit_road, 'لون الشارع', () => pick(roads.first.color, (v) {
            for (final r in roads) {
              r.color = v;
            }
          })),
  ];
}

void _multiProps(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListView(shrinkWrap: true, children: [
            ListTile(title: Text('${a.sel.length} عناصر محددة')),
            ..._colorItems(c, context, a),
            _item(c, Icons.edit_note, 'تعديل الأطوال والعرض والمساحة المعروضة للكل', () {
              final plots = a.selObjs.whereType<Plot>().toList();
              if (plots.isEmpty) return;
              askForm(context, 'نصوص ${plots.length} قطعة', [
                const Fld.text('w', 'العرض المعروض (م) — يُطبَّق على الضلعين الأفقيين'),
                const Fld.text('l', 'الطول المعروض (م) — يُطبَّق على الضلعين الرأسيين'),
                const Fld.text('a', 'المساحة المعروضة (م²)'),
              ]).then((v) {
                if (v == null) return;
                String clean(String s) => s.replaceAll('م²', '').replaceAll('م', '').trim();
                final w = clean(v['w'] as String), l = clean(v['l'] as String), ar = clean(v['a'] as String);
                if (w.isEmpty && l.isEmpty && ar.isEmpty) return;
                a.edit(() {
                  for (final p in plots) {
                    if (a.pr.linkDims && p.pts.length == 4) {
                      final wv = parseNum(w), lv = parseNum(l);
                      final wn = (wv != null && wv > 0) ? wv : null, ln = (lv != null && lv > 0) ? lv : null;
                      final res = fitQuadSides(p.pts, [wn ?? p.edgeLen(0), ln ?? p.edgeLen(1), wn ?? p.edgeLen(2), ln ?? p.edgeLen(3)]);
                      if (res != null) {
                        p.pts = res.map((e) => P(rd(e.x), rd(e.y))).toList();
                        p.clearLabels();
                      }
                      continue;
                    }
                    if (ar.isNotEmpty) p.lab['a'] = '$arم²';
                    if (p.pts.length == 4) {
                      if (w.isNotEmpty) {
                        p.lab['e0'] = '$wم';
                        p.lab['e2'] = '$wم';
                      }
                      if (l.isNotEmpty) {
                        p.lab['e1'] = '$lم';
                        p.lab['e3'] = '$lم';
                      }
                    }
                  }
                });
              });
            }),
            _item(c, Icons.refresh, 'إعادة الأرقام المعروضة للقيم الفعلية', () => a.edit(() {
                  for (final o in a.selObjs.whereType<Plot>()) {
                    o.clearLabels();
                  }
                })),
          ]));
}

void _plotProps(BuildContext context, AppState a, Plot p) {
  final no = TextEditingController(text: p.no);
  final area = TextEditingController(text: p.areaText.replaceAll('م²', ''));
  final n = p.pts.length;
  final isRect = n == 4;
  final edges = <TextEditingController>[for (int i = 0; i < n; i++) TextEditingController(text: p.edgeText(i).replaceAll('م', ''))];
  final init = [for (final t in edges) t.text];
  Widget f(String label, TextEditingController t, {bool num = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(controller: t, keyboardType: num ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true)),
      );
  _sheet(
      context,
      (c) => Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(c).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('خصائص القطعة', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text('الأرقام المعروضة فقط — لا تغيّر الأبعاد الحقيقية. الأبعاد الفعلية: ${fmtNum(p.area)} م²', style: Theme.of(c).textTheme.bodySmall),
                const SizedBox(height: 12),
                StatefulBuilder(
                    builder: (c2, set) => SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('ربط الأبعاد بالرسم'),
                        subtitle: Text(a.pr.linkDims ? 'مفعّل: التعديل أدناه يغيّر أبعاد القطعة فعلياً، والتحجيم يغيّر الأرقام معه' : 'معطّل: التعديل أدناه يغيّر الأرقام المعروضة فقط'),
                        value: a.pr.linkDims,
                        onChanged: (v) {
                          a.toggleLinkDims();
                          set(() {});
                        })),
                StatefulBuilder(
                    builder: (c2, set) => SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('إظهار الدائرة ورقم القطعة'),
                        value: !p.plain,
                        onChanged: (v) {
                          a.edit(() {
                            p.plain = !v;
                            if (v && p.no.isEmpty) p.no = a.pr.nextNo();
                          });
                          if (v && no.text.isEmpty) no.text = p.no;
                          set(() {});
                        })),
                f('رقم القطعة', no),
                f('المساحة المعروضة (م²)', area, num: true),
                if (isRect) ...[
                  f('العرض المعروض (م)', edges[0], num: true),
                  f('الطول المعروض (م)', edges[1], num: true),
                ] else
                  for (int i = 0; i < n; i++) f('الضلع ${i + 1} (م)', edges[i], num: true),
                Row(children: [
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () async {
                            final col = await pickColor(context, current: p.fill);
                            if (col != null) a.edit(() => p.fill = col == -1 ? null : col);
                          },
                          icon: const Icon(Icons.format_color_fill),
                          label: const Text('التعبئة'))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () async {
                            final col = await pickColor(context, current: p.border);
                            if (col != null) a.edit(() => p.border = col == -1 ? null : col);
                          },
                          icon: const Icon(Icons.border_color),
                          label: const Text('الحدود'))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: OutlinedButton.icon(
                          onPressed: () async {
                            final col = await pickColor(context, current: p.circleColor);
                            if (col != null) a.edit(() => p.circleColor = col == -1 ? null : col);
                          },
                          icon: const Icon(Icons.radio_button_unchecked),
                          label: const Text('الدائرة'))),
                  if (a.pr.blockOf([p.id]) != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                        child: OutlinedButton.icon(
                            onPressed: () async {
                              final b = a.pr.blockOf([p.id]);
                              if (b == null) return;
                              final col = await pickColor(context, current: b.color);
                              if (col != null) a.edit(() => b.color = col == -1 ? null : col);
                            },
                            icon: const Icon(Icons.border_outer),
                            label: const Text('الرصيف'))),
                  ],
                ]),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(c);
                      _editSides(context, a, p);
                    },
                    icon: const Icon(Icons.straighten),
                    label: const Text('تعديل أطوال الأضلاع فعلياً (تحريك الحدود)')),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(c);
                      a.subdivideDlg(p);
                    },
                    icon: const Icon(Icons.dashboard_customize),
                    label: const Text('تقسيم الأرض إلى قطع بمساحة مضبوطة')),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(c);
                      a.startSplit();
                    },
                    icon: const Icon(Icons.content_cut),
                    label: const Text('تقسيم بالرسم: ارسم القطعة وأعطِ المساحة وضلعاً أو ضلعين')),
                const SizedBox(height: 12),
                Row(children: [
                  TextButton(
                      onPressed: () {
                        a.resetLabels(p);
                        Navigator.pop(c);
                      },
                      child: const Text('إعادة للقيم الفعلية')),
                  const Spacer(),
                  FilledButton(
                    onPressed: () {
                      if (a.pr.linkDims) {
                        double pv(int i, double d) {
                          final x = parseNum(edges[i].text.replaceAll('م', ''));
                          return (x != null && x > 0) ? x : d;
                        }

                        bool ch(int i) => edges[i].text.trim() != init[i].trim();
                        final List<double> l;
                        if (isRect) {
                          final w = pv(0, p.edgeLen(0)), h = pv(1, p.edgeLen(1));
                          l = [ch(0) ? w : p.edgeLen(0), ch(1) ? h : p.edgeLen(1), ch(0) ? w : p.edgeLen(2), ch(1) ? h : p.edgeLen(3)];
                        } else {
                          l = [for (int i = 0; i < n; i++) ch(i) ? pv(i, p.edgeLen(i)) : p.edgeLen(i)];
                        }
                        final res = resizeSides(p.pts, l);
                        if (res == null) {
                          a.say('هذه الأطوال لا تكوّن شكلاً ممكناً');
                          return;
                        }
                        a.edit(() {
                          p.pts = res.map((e) => P(rd(e.x), rd(e.y))).toList();
                          p.clearLabels();
                          p.no = no.text.trim();
                        });
                        Navigator.pop(c);
                        return;
                      }
                      a.edit(() {
                        p.freezeLabels();
                        p.no = no.text.trim();
                        String clean(String s) => s.trim();
                        final ar = clean(area.text);
                        if (ar.isNotEmpty) p.lab['a'] = '${ar.replaceAll('م²', '')}م²';
                        if (isRect) {
                          final w = clean(edges[0].text), h = clean(edges[1].text);
                          if (w.isNotEmpty) {
                            p.lab['e0'] = '$wم';
                            p.lab['e2'] = '$wم';
                          }
                          if (h.isNotEmpty) {
                            p.lab['e1'] = '$hم';
                            p.lab['e3'] = '$hم';
                          }
                        } else {
                          for (int i = 0; i < n; i++) {
                            final s = clean(edges[i].text);
                            if (s.isNotEmpty) p.lab['e$i'] = '$sم';
                          }
                        }
                      });
                      Navigator.pop(c);
                    },
                    child: const Text('حفظ'),
                  ),
                ]),
              ]),
            ),
          ));
}

/// تعديل طول كل ضلع فعلياً: يحرّك الرؤوس فتتغير الأبعاد الحقيقية والمساحة.
Future<void> _editSides(BuildContext context, AppState a, Plot p) async {
  final n = p.pts.length;
  double r2(double v) => double.parse(v.toStringAsFixed(2));
  final v = await askForm(context, 'أطوال الأضلاع الفعلية', [
    for (int i = 0; i < n; i++) Fld.num('s$i', 'الضلع ${p.sideName(i)} (م)', r2(p.edgeLen(i))),
  ]);
  if (v == null) return;
  final l = [for (int i = 0; i < n; i++) v['s$i'] as double];
  if (l.any((e) => !(e > 0))) return a.say('الأطوال يجب أن تكون أكبر من صفر');
  final res = resizeSides(p.pts, l);
  if (res == null) return a.say('هذه الأطوال لا تكوّن شكلاً ممكناً، عدّل طولاً آخر');
  final out = res.map((e) => P(rd(e.x), rd(e.y))).toList();
  a.edit(() {
    p.pts = out;
    p.clearLabels();
  });
  a.say('تم تعديل الأضلاع، المساحة الآن ${fmtNum(p.area)} م²');
}

void _roadProps(BuildContext context, AppState a, Road r) {
  askForm(context, 'خصائص الشارع', [
    Fld.num('w', 'العرض (م)', r.w),
    Fld.text('n', 'الاسم', r.name),
    Fld.check('sn', 'إظهار الاسم', r.showName),
    Fld.check('d', 'خط وسطي منقط', r.dots),
  ]).then((v) {
    if (v == null) return;
    a.edit(() {
      r.w = (v['w'] as double) > 0 ? v['w'] as double : r.w;
      r.name = v['n'] as String;
      r.showName = v['sn'] == true;
      r.dots = v['d'] == true;
    });
  });
}

void _compassProps(BuildContext context, AppState a, Compass k) {
  askForm(context, 'خصائص سهام الاتجاهات', [
    Fld.num('len', 'طول السهم (م)', k.len),
    Fld.num('fs', 'حجم الكتابة (م)', k.fs),
    Fld.num('rot', 'الدوران (°)', k.rot),
  ]).then((v) {
    if (v == null) return;
    a.edit(() {
      final l = v['len'] as double, f = v['fs'] as double;
      if (l > 0) k.len = l;
      if (f > 0) k.fs = f;
      k.rot = mod360(v['rot'] as double);
    });
  });
}

void _textProps(BuildContext context, AppState a, TextObj t) {
  askForm(context, 'خصائص النص', [Fld.text('s', 'النص', t.s), Fld.num('fs', 'الحجم (م)', t.fs), Fld.num('rot', 'الدوران (°)', t.rot), Fld.check('b', 'عريض', t.bold)]).then((v) {
    if (v == null) return;
    a.edit(() {
      t.s = v['s'] as String;
      t.fs = (v['fs'] as double) > 0 ? v['fs'] as double : t.fs;
      t.rot = mod360(v['rot'] as double);
      t.bold = v['b'] == true;
    });
  });
}

// ------------------------------------------------------------------ الصفحة
void showPageSettings(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListenableBuilder(
            listenable: a,
            builder: (c, _) {
              final pg = a.pr.page;
              return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                Text('إعدادات المخطط', style: Theme.of(c).textTheme.titleMedium),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('اسم المخطط'),
                  subtitle: Text(a.pr.name),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => a.renameProject(a.curId),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: pg.size,
                      decoration: const InputDecoration(labelText: 'حجم الورقة', border: OutlineInputBorder(), isDense: true),
                      items: [for (final k in kSizes.keys) DropdownMenuItem(value: k, child: Text(k))],
                      onChanged: (v) => a.setPage((p) => p.size = v!),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<double>(
                      initialValue: [200.0, 250.0, 500.0, 1000.0, 1500.0, 2000.0, 2500.0, 5000.0].contains(pg.scale) ? pg.scale : 1000.0,
                      decoration: const InputDecoration(labelText: 'مقياس الرسم 1:', border: OutlineInputBorder(), isDense: true),
                      items: [for (final k in [200.0, 250.0, 500.0, 1000.0, 1500.0, 2000.0, 2500.0, 5000.0]) DropdownMenuItem(value: k, child: Text('${k.round()}'))],
                      onChanged: (v) => a.setPage((p) => p.scale = v!),
                    ),
                  ),
                ]),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('أفقي'), value: pg.landscape, onChanged: (v) => a.setPage((p) => p.landscape = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إطار الورقة'), value: pg.frame, onChanged: (v) => a.setPage((p) => p.frame = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('جدول العنوان'), value: pg.titleBlock, onChanged: (v) => a.setPage((p) => p.titleBlock = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('سهم الشمال'), value: pg.north, onChanged: (v) => a.setPage((p) => p.north = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('مقياس رسم'), value: pg.bar, onChanged: (v) => a.setPage((p) => p.bar = v)),
                const Divider(),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إظهار المساحة داخل القطع'), value: a.pr.showArea, onChanged: (v) => a.setOpt(() => a.pr.showArea = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إظهار أطوال الأضلاع'), value: a.pr.showEdges, onChanged: (v) => a.setOpt(() => a.pr.showEdges = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('أسماء الشوارع'), value: a.pr.streetNames, onChanged: (v) => a.setOpt(() => a.pr.streetNames = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('التصاق الرصيف بالشارع'), value: a.pr.stickRoad, onChanged: (v) => a.setOpt(() => a.pr.stickRoad = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('أبيض وأسود للطباعة'), value: a.pr.printBW, onChanged: (v) => a.setOpt(() => a.pr.printBW = v)),
                const Divider(),
                Text('نمط الإخراج', style: Theme.of(c).textTheme.titleSmall),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'classic', label: Text('هندسي أزرق'), icon: Icon(Icons.grid_on)),
                    ButtonSegment(value: 'ivory', label: Text('عاجي'), icon: Icon(Icons.map_outlined)),
                  ],
                  selected: {a.pr.style},
                  onSelectionChanged: (v) => a.setOpt(() => a.pr.style = v.first),
                ),
                if (a.pr.style == 'ivory') ...[
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('لوحة جانبية: الاسم + البوصلة + مفتاح الخريطة'), value: pg.legend, onChanged: (v) => a.setPage((p) => p.legend = v)),
                  SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('أشجار تلقائية على الأرصفة'), value: a.pr.autoTrees, onChanged: (v) => a.setOpt(() => a.pr.autoTrees = v)),
                  if (a.pr.autoTrees) ...[
                    Text('المسافة بين الأشجار: ${a.pr.treeGap.round()} م'),
                    Slider(value: a.pr.treeGap.clamp(8.0, 200.0), min: 8, max: 200, onChanged: (v) => a.setOpt(() => a.pr.treeGap = v.roundToDouble())),
                  ],
                ],
                Text('حجم أرقام الأبعاد عند الإخراج: ×${a.pr.dimScale.toStringAsFixed(1)}'),
                Slider(value: a.pr.dimScale.clamp(0.8, 3.0), min: 0.8, max: 3.0, divisions: 22, onChanged: (v) => a.setOpt(() => a.pr.dimScale = double.parse(v.toStringAsFixed(1)))),
                Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: a.autoFitPage, icon: const Icon(Icons.auto_fix_high), label: const Text('ضبط تلقائي للورقة'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.tonalIcon(onPressed: () => _showPreview(context, a), icon: const Icon(Icons.visibility), label: const Text('معاينة الإخراج'))),
                ]),
                ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.control_camera), title: const Text('إعدادات المغناطيس'), onTap: () => showSnapSettings(context, a)),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: a.fitPaper, icon: const Icon(Icons.crop_landscape), label: const Text('عرض الورقة كاملة')),
              ]);
            },
          ));
}

// ------------------------------------------------------------------ الألوان
void showPalette(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListenableBuilder(
            listenable: a,
            builder: (c, _) {
              final base = a.pr.printBW ? Pal.bw : (a.pr.style == 'ivory' ? Pal.ivory : Pal.light);
              Color cur(String k) => base.withOverrides(a.pr.pal).byKey(k);

              return ListView(shrinkWrap: true, children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('الألوان', style: Theme.of(c).textTheme.titleMedium)),
                for (final e in palKeys.entries)
                  ListTile(
                    leading: Container(width: 28, height: 28, decoration: BoxDecoration(color: cur(e.key), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.black26))),
                    title: Text(e.value),
                    trailing: a.pr.pal.containsKey(e.key) ? const Icon(Icons.edit, size: 18) : null,
                    onTap: () async {
                      final v = await pickColor(context, current: cur(e.key).toARGB32());
                      if (v == null) return;
                      a.setPal(e.key, v == -1 ? null : v);
                    },
                  ),
                const SizedBox(height: 12),
              ]);
            },
          ));
}


// ------------------------------------------------------------------ المغناطيس
void showSnapSettings(BuildContext context, AppState a) {
  _sheet(
      context,
      (c) => ListenableBuilder(
            listenable: a,
            builder: (c, _) {
              final s = a.snapS;
              Widget sw(String t, bool v, void Function(bool) f) => SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(t), value: v, onChanged: (x) => a.setOpt(() => f(x)));
              return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                Text('المغناطيس', style: Theme.of(c).textTheme.titleMedium),
                sw('تشغيل المغناطيس', s.enabled, (v) => s.enabled = v),
                Text('قوة الالتقاط: ${s.radiusPx.round()} بكسل'),
                Slider(value: s.radiusPx, min: 6, max: 40, divisions: 34, onChanged: (v) => a.setOpt(() => s.radiusPx = v)),
                const Divider(),
                sw('رأس برأس / نهايات', s.vertex, (v) => s.vertex = v),
                sw('رأس على ضلع', s.edge, (v) => s.edge = v),
                sw('ضلع بضلع (محاذاة كاملة)', s.edgeEdge, (v) => s.edgeEdge = v),
                sw('منتصف الضلع', s.mid, (v) => s.mid = v),
                sw('تقاطع الخطوط', s.intersection, (v) => s.intersection = v),
                sw('عمودي', s.perpendicular, (v) => s.perpendicular = v),
                sw('امتداد الخطوط', s.extension, (v) => s.extension = v),
                sw('محاذاة أفقية وعمودية', s.align, (v) => s.align = v),
                const Divider(),
                sw('أولوية الرؤوس على الأضلاع', s.vertexFirst, (v) => s.vertexFirst = v),
                sw('التقاط الشبكة', s.grid, (v) => s.grid = v),
                sw('الالتقاط مع الشوارع والأرصفة', s.roads, (v) => s.roads = v),
                sw('تعامد أثناء الرسم', s.ortho, (v) => s.ortho = v),
              ]);
            },
          ));
}


// ------------------------------------------------------------------ الإحصائيات
void showStats(BuildContext context, AppState a) {
  final st = a.stats;
  _sheet(
      context,
      (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text('إحصائيات المخطط', style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (st.count == 0)
              const Text('لا توجد قطع بعد.')
            else ...[
              ListTile(dense: true, title: const Text('عدد القطع'), trailing: Text('${st.count}')),
              ListTile(dense: true, title: const Text('إجمالي المساحة'), trailing: Text('${fmtNum(st.total)} م²')),
              ListTile(dense: true, title: const Text('متوسط المساحة'), trailing: Text('${fmtNum(st.avg)} م²')),
              ListTile(dense: true, title: const Text('أصغر / أكبر قطعة'), trailing: Text('${fmtNum(st.minA)} / ${fmtNum(st.maxA)} م²')),
              const Divider(),
              Text('التوزيع حسب المساحة', style: Theme.of(c).textTheme.titleSmall),
              for (final e in st.groups.entries) ListTile(dense: true, title: Text('${e.key} م²'), trailing: Text('${e.value} قطعة')),
              if (st.mismatch.isNotEmpty) ...[
                const Divider(),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.warning_amber, color: Theme.of(c).colorScheme.error),
                  title: const Text('مساحة مكتوبة تخالف الرسم — رقم القطعة'),
                  subtitle: Text(st.mismatch.join('، ')),
                ),
              ],
              if (st.duplicates.isNotEmpty) ...[
                const Divider(),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.warning_amber, color: Theme.of(c).colorScheme.error),
                  title: const Text('أرقام قطع مكررة'),
                  subtitle: Text(st.duplicates.join('، ')),
                ),
              ],
            ],
          ]));
}

Future<void> _showPreview(BuildContext context, AppState a) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final im = await a.previewImage();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (c) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(title: const Text('معاينة الإخراج'), leading: IconButton(icon: const Icon(Icons.close), onPressed: () => nav.pop())),
        body: InteractiveViewer(maxScale: 8, child: Center(child: RawImage(image: im, fit: BoxFit.contain))),
      ),
    ),
  );
  im.dispose();
}
