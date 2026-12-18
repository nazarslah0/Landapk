// ربط إحداثيات المخطط (أمتار محلية) بإحداثيات الأرض (خط عرض/طول) لعرض الصورة الجوية.
import 'dart:math' as m;
import 'geom.dart';

class GeoRef {
  /// إحداثيات نقطة الارتكاز على الأرض.
  double lat, lng;
  /// موضع نقطة الارتكاز في عالم المخطط (بالأمتار).
  double wx, wy;
  double opacity; // 0..1
  String provider; // google | esri
  bool on;
  GeoRef({required this.lat, required this.lng, required this.wx, required this.wy, this.provider = 'google', this.opacity = 1, this.on = true});

  static const double r = 6378137.0;
  static const double half = m.pi * r; // نصف محيط الكرة بمقياس ميركاتور

  /// معامل تحويل أمتار ميركاتور إلى أمتار حقيقية عند خط العرض.
  double get c => m.cos(lat * m.pi / 180);
  double get mx0 => r * lng * m.pi / 180;
  double get my0 => r * m.log(m.tan(m.pi / 4 + lat * m.pi / 360));

  /// من إحداثيات ميركاتور إلى عالم المخطط (y لأسفل = جنوباً).
  P toWorld(double mx, double my) => P(wx + (mx - mx0) * c, wy - (my - my0) * c);

  /// من عالم المخطط إلى ميركاتور.
  P toMerc(P w) => P(mx0 + (w.x - wx) / c, my0 - (w.y - wy) / c);

  /// من (خط عرض، خط طول) إلى عالم المخطط.
  P fromLatLng(double la, double ln) => toWorld(r * ln * m.pi / 180, r * m.log(m.tan(m.pi / 4 + la * m.pi / 360)));

  /// من عالم المخطط إلى (خط عرض، خط طول).
  (double, double) toLatLng(P w) {
    final mc = toMerc(w);
    final ln = mc.x / r * 180 / m.pi;
    final la = (2 * m.atan(m.exp(mc.y / r)) - m.pi / 2) * 180 / m.pi;
    return (la, ln);
  }

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng, 'wx': wx, 'wy': wy, 'op': opacity, 'pv': provider, 'on': on};

  factory GeoRef.fromJson(Map<String, dynamic> j) => GeoRef(
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        wx: (j['wx'] as num).toDouble(),
        wy: (j['wy'] as num).toDouble(),
        opacity: ((j['op'] as num?) ?? 1).toDouble(),
        provider: (j['pv'] as String?) ?? 'google',
        on: j['on'] != false,
      );

  /// يقرأ "24.7136, 46.6753" (خط العرض ثم الطول) من نص.
  static (double, double)? parse(String s) {
    final ms = RegExp(r'-?\d+(?:\.\d+)?').allMatches(s).map((e) => double.parse(e.group(0)!)).toList();
    if (ms.length < 2) return null;
    final la = ms[0], ln = ms[1];
    if (la.abs() > 85 || ln.abs() > 180) return null;
    return (la, ln);
  }
}
