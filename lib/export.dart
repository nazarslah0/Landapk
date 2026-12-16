// التصدير: PNG / PDF (صورة عالية الدقة داخل صفحة بحجم الورقة) / DXF.
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../core/dxf.dart';
import '../core/project.dart';
import 'palette.dart';
import 'scene.dart';

Future<Uint8List> exportPng(Project pr, Pal pal, ImgStore imgs, {double dpi = 150}) async {
  final im = await renderSheet(pr, pal, imgs, dpi: dpi);
  final bd = await im.toByteData(format: ui.ImageByteFormat.png);
  return bd!.buffer.asUint8List();
}

Future<Uint8List> exportPdf(Project pr, Pal pal, ImgStore imgs, {double dpi = 200}) async {
  final png = await exportPng(pr, pal, imgs, dpi: dpi);
  final doc = pw.Document(title: pr.name, creator: 'Land');
  final fmt = PdfPageFormat(pr.page.wMm * PdfPageFormat.mm, pr.page.hMm * PdfPageFormat.mm);
  doc.addPage(pw.Page(
    pageFormat: fmt,
    margin: pw.EdgeInsets.zero,
    build: (ctx) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill, width: fmt.width, height: fmt.height),
  ));
  return doc.save();
}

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
