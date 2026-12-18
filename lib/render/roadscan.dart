// صورة نقطية لمنطقة الشاشة من مربعات خريطة الشوارع (لاستخراج الشوارع منها).
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../core/geo.dart';
import '../core/geom.dart';
import 'aerial.dart';

class Raster {
  final int w, h, gx0, gy0, z;
  final double mpp; // أمتار ميركاتور لكل بكسل
  final Uint8List rgba;
  Raster(this.w, this.h, this.gx0, this.gy0, this.z, this.mpp, this.rgba);

  /// موضع بكسل (قد يكون كسرياً) في عالم المخطط.
  P toWorld(GeoRef g, double px, double py) => g.toWorld((gx0 + px) * mpp - GeoRef.half, GeoRef.half - (gy0 + py) * mpp);

  /// اللون الأكثر تكراراً حول نقطة في عالم المخطط (نافذة 5×5)، أو null إن كانت خارج الصورة.
  (int, int, int)? colorAt(GeoRef g, P wp) {
    final mc = g.toMerc(wp);
    final px = ((mc.x + GeoRef.half) / mpp).floor() - gx0, py = ((GeoRef.half - mc.y) / mpp).floor() - gy0;
    if (px < 0 || py < 0 || px >= w || py >= h) return null;
    final cnt = <int, int>{};
    int best = -1, bc = 0;
    for (int dy = -2; dy <= 2; dy++) {
      for (int dx = -2; dx <= 2; dx++) {
        final x = px + dx, y = py + dy;
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        final i = (y * w + x) * 4;
        final key = (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
        final c = (cnt[key] ?? 0) + 1;
        cnt[key] = c;
        if (c > bc) {
          bc = c;
          best = key;
        }
      }
    }
    if (best < 0) return null;
    return ((best >> 16) & 255, (best >> 8) & 255, best & 255);
  }
}

/// ينزّل المربعات التي تغطي المستطيل (بإحداثيات المخطط) ويركّبها في صورة واحدة. يعيد null عند الفشل.
Future<Raster?> buildRaster(AerialStore st, GeoRef g, double x0, double y0, double x1, double y1) async {
  final nw = g.toMerc(P(m.min(x0, x1), m.min(y0, y1)));
  final se = g.toMerc(P(m.max(x0, x1), m.max(y0, y1)));
  const half = GeoRef.half;
  int z = m.min(18, AerialStore.maxZoom(g.provider));
  late double mpp;
  late int gx0, gx1, gy0, gy1;
  while (true) {
    mpp = 2 * half / (256.0 * (1 << z));
    gx0 = ((nw.x + half) / mpp).floor();
    gx1 = ((se.x + half) / mpp).ceil();
    gy0 = ((half - nw.y) / mpp).floor();
    gy1 = ((half - se.y) / mpp).ceil();
    final tiles = ((gx1 - 1) ~/ 256 - gx0 ~/ 256 + 1) * ((gy1 - 1) ~/ 256 - gy0 ~/ 256 + 1);
    if (tiles > 64 && z > 15) {
      z--;
      continue;
    }
    if (tiles > 64) return null;
    break;
  }
  final w = gx1 - gx0, h = gy1 - gy0;
  if (w < 16 || h < 16 || w > 2600 || h > 2600) return null;
  final rgba = Uint8List(w * h * 4);
  bool ok = true;
  final jobs = <Future<void>>[];
  for (int ty = gy0 ~/ 256; ty <= (gy1 - 1) ~/ 256; ty++) {
    for (int tx = gx0 ~/ 256; tx <= (gx1 - 1) ~/ 256; tx++) {
      jobs.add(() async {
        final im = await st.fetchNow(g.provider, z, tx, ty);
        if (im == null || im.width != 256 || im.height != 256) {
          ok = false;
          return;
        }
        final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bd == null) {
          ok = false;
          return;
        }
        final src = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
        final cx0 = m.max(gx0, tx * 256), cx1 = m.min(gx1, tx * 256 + 256);
        final cy0 = m.max(gy0, ty * 256), cy1 = m.min(gy1, ty * 256 + 256);
        if (cx1 <= cx0) return;
        for (int gy = cy0; gy < cy1; gy++) {
          final s = ((gy - ty * 256) * 256 + (cx0 - tx * 256)) * 4;
          final d = ((gy - gy0) * w + (cx0 - gx0)) * 4;
          rgba.setRange(d, d + (cx1 - cx0) * 4, src, s);
        }
      }());
    }
  }
  await Future.wait(jobs);
  if (!ok) return null;
  return Raster(w, h, gx0, gy0, z, mpp, rgba);
}
