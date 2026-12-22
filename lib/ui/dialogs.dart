// نماذج الإدخال والحوارات المشتركة.
import 'package:flutter/material.dart';
import '../core/numbers.dart';

enum FT { number, text, choice, check, color }

class Fld {
  final String key, label;
  final FT type;
  final dynamic initial;
  final Map<String, String>? choices; // value -> label
  final String? hint;
  const Fld(this.key, this.label, this.type, {this.initial, this.choices, this.hint});
  const Fld.num(this.key, this.label, double v, {this.hint})
      : type = FT.number,
        initial = v,
        choices = null;
  const Fld.text(this.key, this.label, [String v = '', this.hint])
      : type = FT.text,
        initial = v,
        choices = null;
  const Fld.check(this.key, this.label, bool v)
      : type = FT.check,
        initial = v,
        choices = null,
        hint = null;
  const Fld.choice(this.key, this.label, String v, Map<String, String> c)
      : type = FT.choice,
        initial = v,
        choices = c,
        hint = null;
}

const _swatches = <int>[
  0xFFFBF0D2, 0xFFFBF6E8, 0xFFDCE8F2, 0xFFFDE7C8, 0xFFD8EFD3, 0xFFF6D5D5, 0xFFE6DDF5, 0xFFFFF3B0,
  0xFFFFFFFF, 0xFFB7C0C9, 0xFFDE9585, 0xFFF4A71D, 0xFF3B3F47, 0xFF1D45A0, 0xFF173B5E, 0xFF344054,
  0xFFC2413B, 0xFFD32F2F, 0xFF1D7A46, 0xFF3E9A47, 0xFFB45309, 0xFF6D28D9, 0xFF0E7490, 0xFF000000,
];

/// يحوّل نص لون (#RRGGBB أو RRGGBB أو #RGB أو 0xRRGGBB، وبأرقام عربية أيضاً) إلى 0xFFRRGGBB، أو null إن لم يصلح.
int? parseHexColor(String input) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final sb = StringBuffer();
  for (final ch in input.trim().split('')) {
    final i = ar.indexOf(ch);
    sb.write(i >= 0 ? '$i' : ch);
  }
  var s = sb.toString().toLowerCase().replaceAll('#', '').replaceAll('0x', '').replaceAll(' ', '');
  if (s.isEmpty || !RegExp(r'^[0-9a-f]+$').hasMatch(s)) return null;
  if (s.length == 3) s = s.split('').map((e) => '$e$e').join();
  if (s.length == 8) s = s.substring(0, 6); // RRGGBBAA: الشفافية تُهمل
  if (s.length != 6) return null;
  return 0xFF000000 | int.parse(s, radix: 16);
}

String colorHex(int c) => '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// منتقي الألوان: ألوان جاهزة + إدخال كود Hex + منزلقات RGB. يعيد 0xFFRRGGBB أو -1 (الافتراضي) أو null (إلغاء).
Future<int?> pickColor(BuildContext context, {int? current, bool allowReset = true}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => _ColorSheet(current: current, allowReset: allowReset),
  );
}

class _ColorSheet extends StatefulWidget {
  final int? current;
  final bool allowReset;
  const _ColorSheet({required this.current, required this.allowReset});
  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  late final TextEditingController hex;
  late int rgb;
  String? err;

  @override
  void initState() {
    super.initState();
    rgb = (widget.current ?? 0xFFDCE8F2) & 0xFFFFFF;
    hex = TextEditingController(text: colorHex(rgb));
  }

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  void setRgb(int v, {bool fromText = false}) {
    setState(() {
      rgb = v & 0xFFFFFF;
      err = null;
      if (!fromText) hex.text = colorHex(rgb);
    });
  }

  void apply() {
    final v = parseHexColor(hex.text);
    if (v == null) {
      setState(() => err = 'كود غير صالح — مثال: #1D45A0');
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
    Widget chan(String t, int v, Color col, void Function(int) f) => Row(children: [
          SizedBox(width: 18, child: Text(t)),
          Expanded(child: Slider(value: v.toDouble(), min: 0, max: 255, activeColor: col, onChanged: (x) => f(x.round()))),
          SizedBox(width: 30, child: Text('$v', textAlign: TextAlign.end)),
        ]);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('اختر لوناً', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final s in _swatches)
                GestureDetector(
                  onTap: () => Navigator.pop(context, s),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Color(s),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: widget.current == s ? Theme.of(context).colorScheme.primary : Colors.black26, width: widget.current == s ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const Divider(height: 28),
            Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: Color(0xFF000000 | rgb), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.black26)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: hex,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: 'كود اللون (Hex)', hintText: '#RRGGBB', errorText: err, border: const OutlineInputBorder(), isDense: true),
                  onChanged: (t) {
                    final v = parseHexColor(t);
                    if (v != null) {
                      setRgb(v, fromText: true);
                    } else {
                      setState(() => err = t.trim().isEmpty ? null : 'كود غير صالح');
                    }
                  },
                  onSubmitted: (_) => apply(),
                ),
              ),
            ]),
            chan('R', r, Colors.red, (x) => setRgb((x << 16) | (g << 8) | b)),
            chan('G', g, Colors.green, (x) => setRgb((r << 16) | (x << 8) | b)),
            chan('B', b, Colors.blue, (x) => setRgb((r << 16) | (g << 8) | x)),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(child: FilledButton.icon(onPressed: apply, icon: const Icon(Icons.check), label: const Text('تطبيق اللون'))),
              if (widget.allowReset) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(onPressed: () => Navigator.pop(context, -1), icon: const Icon(Icons.restart_alt), label: const Text('الافتراضي')),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}

/// نموذج حواري. يعيد خريطة القيم أو null عند الإلغاء.
Future<Map<String, dynamic>?> askForm(BuildContext context, String title, List<Fld> fields, {String ok = 'تأكيد'}) {
  final ctl = <String, TextEditingController>{};
  final vals = <String, dynamic>{};
  for (final f in fields) {
    vals[f.key] = f.initial;
    if (f.type == FT.number || f.type == FT.text) {
      final v = f.initial;
      ctl[f.key] = TextEditingController(text: v is double ? _fmt(v) : '${v ?? ''}');
    }
  }
  final errors = <String, String>{};
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      return AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final f in fields) ...[
            if (f.type == FT.number || f.type == FT.text)
              TextField(
                controller: ctl[f.key],
                keyboardType: f.type == FT.number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
                decoration: InputDecoration(labelText: f.label, hintText: f.hint, errorText: errors[f.key], border: const OutlineInputBorder(), isDense: true),
              ),
            if (f.type == FT.check)
              SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(f.label), value: vals[f.key] == true, onChanged: (v) => set(() => vals[f.key] = v)),
            if (f.type == FT.choice)
              DropdownButtonFormField<String>(
                initialValue: vals[f.key] as String?,
                decoration: InputDecoration(labelText: f.label, border: const OutlineInputBorder(), isDense: true),
                items: [for (final e in f.choices!.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => set(() => vals[f.key] = v),
              ),
            const SizedBox(height: 12),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final out = <String, dynamic>{};
              errors.clear();
              for (final f in fields) {
                if (f.type == FT.number) {
                  final t = ctl[f.key]!.text.trim();
                  final v = t.isEmpty ? f.initial as double : parseNum(t);
                  if (v == null) errors[f.key] = 'أدخل رقماً صحيحاً';
                  out[f.key] = v ?? (f.initial as double);
                } else if (f.type == FT.text) {
                  out[f.key] = ctl[f.key]!.text;
                } else {
                  out[f.key] = vals[f.key];
                }
              }
              if (errors.isNotEmpty) {
                set(() {});
                return;
              }
              Navigator.pop(c, out);
            },
            child: Text(ok),
          ),
        ],
      );
    }),
  );
}

String _fmt(double v) {
  var s = v.toStringAsFixed(3);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s;
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'نعم'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r == true;
}
