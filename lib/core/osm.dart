// شوارع من خرائط الشوارع (OpenStreetMap): استعلام Overpass وتحويل الناتج إلى شوارع بالأمتار المحلية.
// الإحداثيات تُحوَّل بواسطة GeoRef نفسه الذي تُثبَّت به الصورة الجوية، فتنطبق الشوارع على الصورة.
import 'dart:math' as m;
import 'geo.dart';
import 'geom.dart';

class OsmRoad {
  final List<P> pts;
  final double w;
  final String name;
  final bool closed;
  final String highway;
  /// true إن كان العرض من وسم width أو lanes في الخريطة، false إن كان تقديراً حسب نوع الشارع.
  final bool measured;
  const OsmRoad(this.pts, this.w, this.name, this.closed, this.highway, this.measured);
}

/// عرض الجزء المسفلت (بدون الأرصفة) التقريبي حسب نوع الشارع، عند غياب العرض في الخريطة.
const Map<String, double> osmDefaultWidth = {
  'motorway': 14,
  'trunk': 14,
  'primary': 14,
  'secondary': 12,
  'tertiary': 10,
  'unclassified': 8,
  'residential': 8,
  'living_street': 6,
  'service': 5,
  'motorway_link': 6,
  'trunk_link': 6,
  'primary_link': 6,
  'secondary_link': 6,
  'tertiary_link': 6,
};

double? _parseWidth(String? s) {
  if (s == null) return null;
  final mt = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(s);
  if (mt == null) return null;
  double? v = double.tryParse(mt.group(0)!.replaceAll(',', '.'));
  if (v == null) return null;
  final low = s.toLowerCase();
  if (low.contains('ft') || low.contains("'")) v *= .3048;
  return (v >= 1 && v <= 80) ? v : null;
}

/// يعيد (العرض، هل هو من بيانات الخريطة).
(double, bool) osmWidth(Map<String, dynamic> tags, {double fixed = 0}) {
  if (fixed > 0) return (fixed, true);
  final tw = _parseWidth(tags['width']?.toString());
  if (tw != null) return (tw, true);
  final ln = int.tryParse((tags['lanes'] ?? '').toString());
  if (ln != null && ln > 0 && ln <= 12) return (ln * 3.5, true);
  final hw = (tags['highway'] ?? '').toString();
  return (osmDefaultWidth[hw] ?? 8.0, false);
}

String osmQuery(double south, double west, double north, double east, {bool service = false}) {
  final kinds = [
    'motorway', 'trunk', 'primary', 'secondary', 'tertiary', 'unclassified', 'residential', 'living_street',
    'motorway_link', 'trunk_link', 'primary_link', 'secondary_link', 'tertiary_link',
    if (service) 'service',
  ].join('|');
  final b = '${south.toStringAsFixed(6)},${west.toStringAsFixed(6)},${north.toStringAsFixed(6)},${east.toStringAsFixed(6)}';
  return '[out:json][timeout:25];way["highway"~"^($kinds)\$"]($b);out tags geom;';
}

/// يقسّم خطاً إلى مقاطع تقع داخل المستطيل (الأجزاء الخارجة تُهمل).
List<List<P>> _clipRuns(List<P> pts, double x0, double y0, double x1, double y1) {
  final out = <List<P>>[];
  var cur = <P>[];
  for (int i = 0; i + 1 < pts.length; i++) {
    final a = pts[i], b = pts[i + 1];
    final hit = m.max(a.x, b.x) >= x0 && m.min(a.x, b.x) <= x1 && m.max(a.y, b.y) >= y0 && m.min(a.y, b.y) <= y1;
    if (hit) {
      if (cur.isEmpty) cur.add(a);
      cur.add(b);
    } else if (cur.isNotEmpty) {
      out.add(cur);
      cur = <P>[];
    }
  }
  if (cur.length >= 2) out.add(cur);
  return out;
}

/// يحوّل ناتج Overpass (out geom) إلى شوارع. المستطيل (x0,y0,x1,y1) بإحداثيات المخطط لقص ما يخرج عن المنطقة.
List<OsmRoad> osmRoadsFromJson(Map<String, dynamic> j, GeoRef g,
    {double fixedWidth = 0, double x0 = -1e12, double y0 = -1e12, double x1 = 1e12, double y1 = 1e12}) {
  final out = <OsmRoad>[];
  final els = (j['elements'] as List?) ?? const [];
  for (final e in els) {
    if (e is! Map || e['type'] != 'way') continue;
    final tags = Map<String, dynamic>.from((e['tags'] as Map?) ?? const {});
    if (!tags.containsKey('highway')) continue;
    if (tags['area'] == 'yes') continue;
    final geom = (e['geometry'] as List?) ?? const [];
    final pts = <P>[];
    for (final n in geom) {
      if (n is! Map) continue;
      final la = (n['lat'] as num?)?.toDouble(), ln = (n['lon'] as num?)?.toDouble();
      if (la == null || ln == null) continue;
      pts.add(g.fromLatLng(la, ln));
    }
    if (pts.length < 2) continue;
    final wd = osmWidth(tags, fixed: fixedWidth);
    final name = (tags['name:ar'] ?? tags['name'] ?? '').toString();
    final hw = tags['highway'].toString();
    final runs = _clipRuns(pts, x0, y0, x1, y1);
    for (final r in runs) {
      final closed = runs.length == 1 && r.length == pts.length && r.length > 3 && r.first.distTo(r.last) < 1e-6;
      out.add(OsmRoad(closed ? r.sublist(0, r.length - 1) : r, wd.$1, name, closed, hw, wd.$2));
    }
  }
  return out;
}
