// طبقة الصورة الجوية: تنزيل مربعات الخريطة (Web Mercator) وعرضها خلف المخطط مثبّتة جغرافياً.
// المصدر الافتراضي: أقمار جوجل الصناعية بدون أسماء أو علامات (lyrs=s).
import 'dart:io';
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../core/geo.dart';
import '../core/geom.dart';
import 'scene.dart' show Vp;

class AerialStore {
  final Map<String, ui.Image> _cache = {};
  final List<String> _order = [];
  final Set<String> _pending = {};
  final Set<String> _failed = {};
  final List<String> _queue = [];
  int _active = 0;
  HttpClient? _http;
  bool _errShown = false;
  void Function()? onUpdate;
  void Function(String)? onError;

  static String url(String prov, int z, int x, int y) {
    switch (prov) {
      case 'esri':
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$x';
      case 'esrist':
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/$z/$y/$x';
      case 'gmap':
        return 'https://mt1.google.com/vt/lyrs=m&x=$x&y=$y&z=$z';
      case 'osm':
        return 'https://tile.openstreetmap.org/$z/$x/$y.png';
      default:
        return 'https://mt1.google.com/vt/lyrs=s&x=$x&y=$y&z=$z';
    }
  }

  /// أعلى مستوى تكبير تتوفر عنده مربعات المصدر (بعده تُكبَّر مربعات المستوى الأخير).
  static int maxZoom(String prov) => prov == 'osm' ? 19 : (prov == 'esrist' ? 19 : 20);

  ui.Image? peek(String prov, int z, int x, int y) => _cache['$prov/$z/$x/$y'];

  /// يعيد المربع إن كان جاهزاً، وإلا يبدأ تنزيله.
  ui.Image? request(String prov, int z, int x, int y) {
    final k = '$prov/$z/$x/$y';
    final im = _cache[k];
    if (im != null) return im;
    if (!_pending.contains(k) && !_failed.contains(k)) {
      _pending.add(k);
      _queue.add(k);
      _pump();
    }
    return null;
  }

  /// ينزّل مربعاً وينتظره (لاستخراج الشوارع). يعيد null عند الفشل.
  Future<ui.Image?> fetchNow(String prov, int z, int x, int y) async {
    final k = '$prov/$z/$x/$y';
    if (_cache[k] != null) return _cache[k];
    for (int i = 0; i < 100 && _pending.contains(k); i++) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (_cache[k] != null) return _cache[k];
    }
    if (_cache[k] != null) return _cache[k];
    _failed.remove(k);
    _pending.add(k);
    await _load(k);
    return _cache[k];
  }

  void retry() {
    _failed.clear();
    _errShown = false;
  }

  void _pump() {
    while (_active < 6 && _queue.isNotEmpty) {
      final k = _queue.removeLast(); // الأحدث طلباً أولاً (المنطقة الظاهرة حالياً)
      _active++;
      _load(k).whenComplete(() {
        _active--;
        _pump();
      });
    }
  }

  Future<void> _load(String k) async {
    try {
      final p = k.split('/');
      final cl = _http ??= (HttpClient()
        ..maxConnectionsPerHost = 8
        ..connectionTimeout = const Duration(seconds: 10));
      final req = await cl.getUrl(Uri.parse(url(p[0], int.parse(p[1]), int.parse(p[2]), int.parse(p[3])))).timeout(const Duration(seconds: 15));
      req.headers.set('User-Agent', p[0] == 'osm' ? 'LandMap/1.0 (Flutter)' : 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Mobile Safari/537.36');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final b = BytesBuilder(copy: false);
      await for (final ch in res) {
        b.add(ch);
      }
      final codec = await ui.instantiateImageCodec(b.takeBytes());
      final fr = await codec.getNextFrame();
      codec.dispose();
      _cache[k] = fr.image;
      _order.add(k);
      if (_order.length > 260) {
        final old = _order.removeAt(0);
        _cache.remove(old)?.dispose();
      }
      onUpdate?.call();
    } catch (e) {
      _failed.add(k);
      if (!_errShown) {
        _errShown = true;
        onError?.call('تعذّر تحميل الصورة الجوية، تأكد من الإنترنت');
      }
    } finally {
      _pending.remove(k);
    }
  }
}

/// يرسم المربعات الظاهرة بدقة تناسب التكبير الحالي، مع الاستعانة بمربعات أقل دقة ريثما يكتمل التنزيل.
void drawAerial(ui.Canvas c, ui.Size size, GeoRef g, Vp v, AerialStore st) {
  final a = v.s2w(ui.Offset.zero), b = v.s2w(ui.Offset(size.width, size.height));
  final nw = g.toMerc(P(m.min(a.x, b.x), m.min(a.y, b.y)));
  final se = g.toMerc(P(m.max(a.x, b.x), m.max(a.y, b.y)));
  final zf = m.log(156543.03392 * g.c * v.k) / m.ln2;
  int z = zf.round().clamp(2, AerialStore.maxZoom(g.provider)).toInt();
  const half = GeoRef.half;
  int tx0 = 0, tx1 = 0, ty0 = 0, ty1 = 0;
  double tsz = 0;
  while (true) {
    final n = 1 << z;
    tsz = 2 * half / n;
    tx0 = ((nw.x + half) / tsz).floor().clamp(0, n - 1).toInt();
    tx1 = ((se.x + half) / tsz).floor().clamp(0, n - 1).toInt();
    ty0 = ((half - nw.y) / tsz).floor().clamp(0, n - 1).toInt();
    ty1 = ((half - se.y) / tsz).floor().clamp(0, n - 1).toInt();
    if ((tx1 - tx0 + 1) * (ty1 - ty0 + 1) > 90 && z > 2) {
      z--;
      continue;
    }
    break;
  }
  final paint = ui.Paint()
    ..color = ui.Color.fromRGBO(255, 255, 255, g.opacity)
    ..filterQuality = ui.FilterQuality.medium;
  for (int ty = ty0; ty <= ty1; ty++) {
    for (int tx = tx0; tx <= tx1; tx++) {
      final left = -half + tx * tsz, top = half - ty * tsz;
      final p0 = v.w2s(g.toWorld(left, top)), p1 = v.w2s(g.toWorld(left + tsz, top - tsz));
      final dst = ui.Rect.fromPoints(p0, p1).inflate(.4);
      var im = st.request(g.provider, z, tx, ty);
      ui.Rect? src;
      if (im != null) {
        src = ui.Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble());
      } else {
        for (int d = 1; d <= 4 && z - d >= 0; d++) {
          final pim = st.peek(g.provider, z - d, tx >> d, ty >> d);
          if (pim != null) {
            final sz = pim.width / (1 << d);
            src = ui.Rect.fromLTWH(((tx & ((1 << d) - 1)) * sz).toDouble(), ((ty & ((1 << d) - 1)) * sz).toDouble(), sz.toDouble(), sz.toDouble());
            im = pim;
            break;
          }
        }
      }
      if (im == null || src == null) continue;
      c.drawImageRect(im, src, dst, paint);
    }
  }
}
