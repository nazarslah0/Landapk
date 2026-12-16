// التصدير: PNG / PDF (صورة عالية الدقة داخل صفحة بحجم الورقة) / DXF.
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../core/dxf.dart';
import '../core/project.dart';
import 'palette.dart';
import 'scene.dart';
import 'svg.dart';

/// أعلى دقة مطلوبة دائماً. إن فشل الجهاز في تخصيص الذاكرة تُخفَّض تلقائياً بالقدر الأدنى الذي ينجح.
const double kMaxDpi = 600;

/// الدقة التي نجح بها آخر تصدير.
double lastExportDpi = kMaxDpi;

Future<Uint8List> exportPng(Project pr, Pal pal, ImgStore imgs) async {
  double dpi = kMaxDpi;
  while (true) {
    try {
      final im = await renderSheet(pr, pal, imgs, dpi: dpi);
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      im.dispose();
      lastExportDpi = dpi;
      return bd!.buffer.asUint8List();
    } catch (e) {
      if (dpi <= 100) rethrow;
      dpi *= .85;
    }
  }
}

/// PDF بأعلى دقة: تُرسم الورقة على مربعات (tiles) متراكبة قليلاً ثم تُركّب بمقاس الورقة الحقيقي.
Future<Uint8List> exportPdf(Project pr, Pal pal, ImgStore imgs, {void Function(String)? progress}) async {
  double dpi = kMaxDpi;
  while (true) {
    try {
      final r = await _pdfAt(pr, pal, imgs, dpi, progress);
      lastExportDpi = dpi;
      return r;
    } catch (e) {
      if (dpi <= 100) rethrow;
      dpi *= .85;
    }
  }
}

Future<Uint8List> _pdfAt(Project pr, Pal pal, ImgStore imgs, double d, void Function(String)? progress) async {
  final pg = pr.page;
  final pxPerMm = d / 25.4;
  final w = (pg.wMm * pxPerMm).round(), h = (pg.hMm * pxPerMm).round();
  const tileSz = 2800;
  const overlap = 2; // تراكب بكسلين لإخفاء خطوط الالتحام
  final nx = (w / tileSz).ceil(), ny = (h / tileSz).ceil();
  final fmt = PdfPageFormat(pg.wMm * PdfPageFormat.mm, pg.hMm * PdfPageFormat.mm);
  final ptPerPx = fmt.width / w;
  final items = <pw.Widget>[];
  int done = 0;
  for (int ty = 0; ty < ny; ty++) {
    for (int tx = 0; tx < nx; tx++) {
      final x0 = tx * tileSz, y0 = ty * tileSz;
      final x1 = (x0 + tileSz + overlap).clamp(0, w), y1 = (y0 + tileSz + overlap).clamp(0, h);
      final rect = ui.Rect.fromLTRB(x0.toDouble(), y0.toDouble(), x1.toDouble(), y1.toDouble());
      final im = await renderSheet(pr, pal, imgs, dpi: d, tile: rect);
      final bd = await im.toByteData(format: ui.ImageByteFormat.png);
      im.dispose();
      final img = pw.MemoryImage(bd!.buffer.asUint8List());
      items.add(pw.Positioned(
        left: x0 * ptPerPx,
        top: y0 * ptPerPx,
        child: pw.Image(img, width: (x1 - x0) * ptPerPx, height: (y1 - y0) * ptPerPx, fit: pw.BoxFit.fill),
      ));
      done++;
      progress?.call('جارٍ التجهيز… $done/${nx * ny}');
      await Future<void>.delayed(Duration.zero);
    }
  }
  final doc = pw.Document(title: pr.name, creator: 'Land');
  doc.addPage(pw.Page(
    pageFormat: fmt,
    margin: pw.EdgeInsets.zero,
    build: (ctx) => pw.SizedBox(width: fmt.width, height: fmt.height, child: pw.Stack(children: items)),
  ));
  return doc.save();
}

/// SVG متجهي (دقة لا نهائية).
Uint8List exportSvgBytes(Project pr, Pal pal) => utf8Bytes(exportSvg(pr, pal));

Uint8List exportDxf(Project pr) => utf8Bytes(projectToDxf(pr));

Uint8List utf8Bytes(String s) => Uint8List.fromList(s.runes.expand((r) {
      if (r < 0x80) return [r];
      if (r < 0x800) return [0xC0 | (r >> 6), 0x80 | (r & 63)];
      if (r < 0x10000) return [0xE0 | (r >> 12), 0x80 | ((r >> 6) & 63), 0x80 | (r & 63)];
      return [0xF0 | (r >> 18), 0x80 | ((r >> 12) & 63), 0x80 | ((r >> 6) & 63), 0x80 | (r & 63)];
    }).toList());

/// جدول القطع CSV (المساحة المعتمدة = الرقم المعروض).
String plotsCsv(Project pr) {
  final sb = StringBuffer('﻿رقم القطعة,المساحة (م²),المحيط (م)\n');
  double tot = 0;
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    final a = p.shownArea;
    tot += a;
    double per = 0;
    for (int i = 0; i < p.pts.length; i++) {
      per += p.edgeLen(i);
    }
    sb.writeln('${p.no},${a.toStringAsFixed(2)},${per.toStringAsFixed(2)}');
  }
  sb.writeln('المجموع,${tot.toStringAsFixed(2)},');
  return sb.toString();
}
