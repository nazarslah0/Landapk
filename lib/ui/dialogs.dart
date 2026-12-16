// نماذج الإدخال والحوارات المشتركة.
import 'package:flutter/material.dart';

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
  0xFFDCE8F2, 0xFFFDE7C8, 0xFFD8EFD3, 0xFFF6D5D5, 0xFFE6DDF5, 0xFFFFF3B0, 0xFFFFFFFF, 0xFFB7C0C9,
  0xFF173B5E, 0xFF344054, 0xFFC2413B, 0xFF1D7A46, 0xFFB45309, 0xFF6D28D9, 0xFF0E7490, 0xFF000000,
];

Future<int?> pickColor(BuildContext context, {int? current, bool allowReset = true}) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('اختر لوناً', style: Theme.of(c).textTheme.titleMedium),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final s in _swatches)
              GestureDetector(
                onTap: () => Navigator.pop(c, s),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Color(s),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: current == s ? Theme.of(c).colorScheme.primary : Colors.black26, width: current == s ? 3 : 1),
                  ),
                ),
              ),
          ]),
          if (allowReset) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => Navigator.pop(c, -1), icon: const Icon(Icons.restart_alt), label: const Text('الافتراضي')),
          ],
        ]),
      ),
    ),
  );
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
                decoration: InputDecoration(labelText: f.label, hintText: f.hint, border: const OutlineInputBorder(), isDense: true),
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
              for (final f in fields) {
                if (f.type == FT.number) {
                  final v = double.tryParse(ctl[f.key]!.text.trim().replaceAll(',', '.').replaceAll('٫', '.'));
                  out[f.key] = v ?? (f.initial as double);
                } else if (f.type == FT.text) {
                  out[f.key] = ctl[f.key]!.text;
                } else {
                  out[f.key] = vals[f.key];
                }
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
