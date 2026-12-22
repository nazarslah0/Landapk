// التصدير: PNG / PDF بأعلى دقة (600dpi) / SVG متجهي / DXF / CSV.
// الصورة والـ PDF يُبنيان على مربعات صغيرة ويُكتبان تدفقياً (بدون صورة ضخمة واحدة في الذاكرة)،
// لذلك لا تفشل مهما كبرت الورقة أو كثرت العناصر.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../core/dxf.dart';
import '../core/project.dart';
import 'palette.dart';
import 'scene.dart';
import 'svg.dart';

const double kMaxDpi = 600;

/// الدقة التي تم بها آخر تصدير.
double lastExportDpi = kMaxDpi;

const int _tile = 2048; // أبعاد المربع بالبكسل (آمنة لأي معالج رسوم)

// ------------------------------------------------------------------ أدوات
final List<int> _crcTable = () {
  final t = List<int>.filled(256, 0);
  for (int n = 0; n < 256; n++) {
    int c = n;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
    }
    t[n] = c;
  }
  return t;
}();

int _crc(List<int> bytes, [int crc = 0xFFFFFFFF]) {
  for (final b in bytes) {
    crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return crc;
}

void _u32(BytesBuilder b, int v) => b.add([(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255]);

void _chunk(BytesBuilder out, String type, List<int> data) {
  _u32(out, data.length);
  final td = <int>[...type.codeUnits, ...data];
  out.add(td);
  _u32(out, _crc(td) ^ 0xFFFFFFFF);
}

Uint8List _rgba(ByteData bd) => bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);

/// رسم مربع من الورقة وإرجاعه RGBA خاماً.
Future<Uint8List> _renderTile(Project pr, Pal pal, ImgStore imgs, double dpi, int x0, int y0, int tw, int th) async {
  final im = await renderSheet(pr, pal, imgs, dpi: dpi, tile: ui.Rect.fromLTWH(x0.toDouble(), y0.toDouble(), tw.toDouble(), th.toDouble()));
  final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  im.dispose();
  return Uint8List.fromList(_rgba(bd!));
}

// ------------------------------------------------------------------ PNG
/// PNG بأعلى دقة: يُرسم شريطاً بعد شريط ويُضغط تدفقياً فلا يحتاج ذاكرة بحجم الصورة كاملة.
Future<Uint8List> exportPng(Project pr, Pal pal, ImgStore imgs, {double dpi = kMaxDpi, void Function(String)? progress}) async {
  final pg = pr.page;
  final d = dpi;
  final pxPerMm = d / 25.4;
  final w = (pg.wMm * pxPerMm).round(), h = (pg.hMm * pxPerMm).round();
  final idat = BytesBuilder();
  final sink = ByteConversionSink.withCallback((acc) => idat.add(acc));
  final zs = ZLibEncoder(level: 6).startChunkedConversion(sink);
  final stride = w * 3 + 1;
  final nBands = (h / _tile).ceil(), nCols = (w / _tile).ceil();
  for (int by = 0; by < nBands; by++) {
    final y0 = by * _tile, bh = (h - y0) < _tile ? h - y0 : _tile;
    final rows = Uint8List(stride * bh); // مرشّح 0 لكل سطر (القيمة الافتراضية)
    for (int bx = 0; bx < nCols; bx++) {
      final x0 = bx * _tile, tw = (w - x0) < _tile ? w - x0 : _tile;
      final px = await _renderTile(pr, pal, imgs, d, x0, y0, tw, bh);
      for (int r = 0; r < bh; r++) {
        int si = r * tw * 4, di = r * stride + 1 + x0 * 3;
        for (int c = 0; c < tw; c++) {
          rows[di] = px[si];
          rows[di + 1] = px[si + 1];
          rows[di + 2] = px[si + 2];
          di += 3;
          si += 4;
        }
      }
      await Future<void>.delayed(Duration.zero);
    }
    zs.add(rows);
    progress?.call('جارٍ التجهيز… ${by + 1}/$nBands');
  }
  zs.close();
  final out = BytesBuilder();
  out.add([137, 80, 78, 71, 13, 10, 26, 10]);
  final ihdr = BytesBuilder();
  _u32(ihdr, w);
  _u32(ihdr, h);
  ihdr.add([8, 2, 0, 0, 0]);
  _chunk(out, 'IHDR', ihdr.toBytes());
  final ppm = (d / 0.0254).round();
  final phys = BytesBuilder();
  _u32(phys, ppm);
  _u32(phys, ppm);
  phys.add([1]);
  _chunk(out, 'pHYs', phys.toBytes());
  _chunk(out, 'IDAT', idat.toBytes());
  _chunk(out, 'IEND', const []);
  lastExportDpi = d;
  return out.toBytes();
}

// ------------------------------------------------------------------ PDF
/// PDF بأعلى دقة مكتوب يدوياً: كل مربع صورة RGB مضغوطة (Flate) بمقاس الورقة الحقيقي.
Future<Uint8List> exportPdf(Project pr, Pal pal, ImgStore imgs, {double dpi = kMaxDpi, void Function(String)? progress}) async {
  final pg = pr.page;
  final d = dpi;
  final pxPerMm = d / 25.4;
  final w = (pg.wMm * pxPerMm).round(), h = (pg.hMm * pxPerMm).round();
  final pageW = pg.wMm * 72 / 25.4, pageH = pg.hMm * 72 / 25.4;
  final ptPerPx = pageW / w;
  const overlap = 2; // تراكب بكسلين لإخفاء خطوط الالتحام
  final nx = (w / _tile).ceil(), ny = (h / _tile).ceil();
  final comp = <Uint8List>[];
  final dims = <List<int>>[]; // w,h
  final place = <List<double>>[]; // x,y,w,h بالنقاط
  int done = 0;
  for (int ty = 0; ty < ny; ty++) {
    for (int tx = 0; tx < nx; tx++) {
      final x0 = tx * _tile, y0 = ty * _tile;
      final x1 = (x0 + _tile + overlap) > w ? w : x0 + _tile + overlap;
      final y1 = (y0 + _tile + overlap) > h ? h : y0 + _tile + overlap;
      final tw = x1 - x0, th = y1 - y0;
      final px = await _renderTile(pr, pal, imgs, d, x0, y0, tw, th);
      final rgb = Uint8List(tw * th * 3);
      int si = 0, di = 0;
      for (int i = 0; i < tw * th; i++) {
        rgb[di] = px[si];
        rgb[di + 1] = px[si + 1];
        rgb[di + 2] = px[si + 2];
        di += 3;
        si += 4;
      }
      comp.add(Uint8List.fromList(ZLibCodec(level: 6).encode(rgb)));
      dims.add([tw, th]);
      place.add([x0 * ptPerPx, pageH - (y0 + th) * ptPerPx, tw * ptPerPx, th * ptPerPx]);
      done++;
      progress?.call('جارٍ التجهيز… $done/${nx * ny}');
      await Future<void>.delayed(Duration.zero);
    }
  }
  final bb = BytesBuilder();
  final offs = <int>[];
  void add(String s) => bb.add(latin1.encode(s));
  void begin(int n) {
    offs.add(bb.length);
    add('$n 0 obj\n');
  }

  bb.add([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34, 0x0A, 0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);
  begin(1);
  add('<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
  begin(2);
  add('<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n');
  final xo = StringBuffer();
  for (int i = 0; i < comp.length; i++) {
    xo.write('/Im$i ${5 + i} 0 R ');
  }
  begin(3);
  add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageW.toStringAsFixed(3)} ${pageH.toStringAsFixed(3)}] '
      '/Resources << /XObject << $xo>> >> /Contents 4 0 R >>\nendobj\n');
  final cs = StringBuffer();
  for (int i = 0; i < comp.length; i++) {
    final p = place[i];
    cs.write('q ${p[2].toStringAsFixed(3)} 0 0 ${p[3].toStringAsFixed(3)} ${p[0].toStringAsFixed(3)} ${p[1].toStringAsFixed(3)} cm /Im$i Do Q\n');
  }
  final cbytes = latin1.encode(cs.toString());
  begin(4);
  add('<< /Length ${cbytes.length} >>\nstream\n');
  bb.add(cbytes);
  add('\nendstream\nendobj\n');
  for (int i = 0; i < comp.length; i++) {
    begin(5 + i);
    add('<< /Type /XObject /Subtype /Image /Width ${dims[i][0]} /Height ${dims[i][1]} /ColorSpace /DeviceRGB '
        '/BitsPerComponent 8 /Filter /FlateDecode /Length ${comp[i].length} >>\nstream\n');
    bb.add(comp[i]);
    add('\nendstream\nendobj\n');
  }
  final xref = bb.length;
  final n = offs.length + 1;
  add('xref\n0 $n\n0000000000 65535 f \n');
  for (final o in offs) {
    add('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  add('trailer\n<< /Size $n /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  lastExportDpi = d;
  return bb.toBytes();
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
  final sb = StringBuffer('﻿رقم القطعة,المساحة (م²),المحيط (م),المساحة من الرسم (م²)\n');
  double tot = 0;
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    final a = p.shownArea;
    tot += a;
    double per = 0;
    for (int i = 0; i < p.pts.length; i++) {
      per += p.edgeLen(i);
    }
    sb.writeln('${p.no},${a.toStringAsFixed(2)},${per.toStringAsFixed(2)},${p.area.toStringAsFixed(2)}');
  }
  sb.writeln('المجموع,${tot.toStringAsFixed(2)},,');
  return sb.toString();
}
