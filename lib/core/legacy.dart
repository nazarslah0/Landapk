// مستورد ملفات .lmap القديمة (الإصدار 2 من نسخة WebView) إلى النموذج الجديد.
import 'dart:convert';
import 'geom.dart';
import 'model.dart';
import 'project.dart';

int? _col(dynamic v) {
  if (v is! String || v.isEmpty || v[0] != '#') return null;
  var h = v.substring(1);
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6) return null;
  final n = int.tryParse(h, radix: 16);
  return n == null ? null : 0xFF000000 | n;
}

double _n(dynamic v, [double d = 0]) => v is num ? v.toDouble() : (double.tryParse('$v') ?? d);
List<P> _pl(dynamic l) => (l as List).map((e) => P(_n(e[0]), _n(e[1]))).toList();

/// يقبل نص JSON لمشروع بصيغة v2 أو v3، ويعيد Project.
Project importProject(String text) {
  final j = jsonDecode(text) as Map<String, dynamic>;
  final pr = Project();
  if (j['v'] == 3) {
    pr.loadJson(j);
    return pr;
  }
  if (j['v'] != 2) throw const FormatException('صيغة ملف غير مدعومة');
  pr.layers = [];
  for (final l in (j['L'] as List? ?? [])) {
    final c = _col(l['c']) ?? 0xFF9AA4B2;
    pr.layers.add(Layer(l['n'] as String, (l['ar'] ?? l['n']) as String, c, visible: l['v'] != 0 && l['v'] != false, locked: l['l'] == 1 || l['l'] == true));
  }
  if (pr.layers.isEmpty) pr.layers = Project.defaultLayers();
  for (final d in Project.defaultLayers()) {
    if (!pr.layers.any((x) => x.name == d.name)) pr.layers.add(d);
  }
  final pg = j['PG'];
  if (pg is Map) {
    pr.page
      ..size = (pg['s'] ?? 'A3') as String
      ..landscape = pg['o'] != 'p'
      ..scale = _n(pg['sc'], 1000)
      ..ox = _n(pg['ox'])
      ..oy = _n(pg['oy']);
    if (!kSizes.containsKey(pr.page.size)) pr.page.size = 'A3';
  }
  final mt = j['M'];
  if (mt is Map) {
    pr.name = (mt['name'] ?? 'مخطط') as String;
    pr.page
      ..frame = mt['frame'] != false
      ..titleBlock = mt['tb'] == 1 || mt['tb'] == true
      ..north = mt['north'] == 1 || mt['north'] == true
      ..bar = mt['bar'] == 1 || mt['bar'] == true;
  }
  final s = j['S'];
  if (s is Map) {
    pr.streetNames = s['streetNames'] != false;
    pr.stickRoad = s['stick'] != false;
  }
  if (j['I'] is Map) (j['I'] as Map).forEach((k, v) => pr.images[k.toString()] = _stripDataUrl(v.toString()));
  final src = j['O'] as List? ?? [];
  int mx = 0;
  for (final raw in src) {
    final o = Map<String, dynamic>.from(raw as Map);
    final id = (o['id'] as num?)?.toInt() ?? ++mx;
    if (id > mx) mx = id;
    final ly = (o['ly'] ?? '0') as String;
    Obj? r;
    switch (o['k']) {
      case 'plot':
        r = _plot(o, id, ly);
        break;
      case 'road':
        r = Road(id, ly, _pl(o['pts']), _n(o['w'], 10))
          ..closed = o['closed'] == true
          ..name = (o['name'] ?? '') as String
          ..color = _col(o['c'])
          ..showName = o['sn'] != false && o['sn'] != 0
          ..dots = o['d'] != false && o['d'] != 0;
        break;
      case 'pl':
        r = Line(id, ly, _pl(o['pts']))
          ..closed = o['closed'] == true
          ..color = _col(o['col'])
          ..lw = _n(o['lw'], 1.5);
        break;
      case 'circle':
        r = CircleObj(id, ly, P(_n(o['c'][0]), _n(o['c'][1])), _n(o['r']))..color = _col(o['col']);
        break;
      case 'dim':
        r = Dim(id, ly, P(_n(o['a'][0]), _n(o['a'][1])), P(_n(o['b'][0]), _n(o['b'][1])), _n(o['off'], 2));
        break;
      case 'text':
        r = TextObj(id, ly, (o['s'] ?? '') as String, P(_n(o['x']), _n(o['y'])))
          ..fs = _n(o['fs'], 1)
          ..rot = _n(o['rot'])
          ..color = _col(o['col'])
          ..bold = o['b'] == 1 || o['b'] == true;
        break;
      case 'img':
        r = ImageObj(id, ly, (o['ref'] ?? '') as String, P(_n(o['x']), _n(o['y'])), _n(o['w'], 10), _n(o['h'], 10))
          ..rot = _n(o['rot'])
          ..opacity = _n(o['op'], .6)
          ..name = (o['nm'] ?? '') as String;
        break;
    }
    if (r == null) continue;
    r.hidden = o['hid'] == 1 || o['hid'] == true;
    r.locked = o['lk'] == 1 || o['lk'] == true;
    pr.objs.add(r);
  }
  for (final b in (j['B'] as List? ?? [])) {
    final ids = (b['ids'] as List).map((e) => (e as num).toInt()).toList();
    pr.blocks.add(Block(ids, _n(b['w'], 3), color: _col(b['color'])));
  }
  pr.nextId = (j['n'] is num ? (j['n'] as num).toInt() : 0) > mx ? (j['n'] as num).toInt() : mx + 1;
  return pr;
}

String _stripDataUrl(String s) {
  final i = s.indexOf('base64,');
  return i >= 0 ? s.substring(i + 7) : s;
}

Plot _plot(Map<String, dynamic> o, int id, String ly) {
  List<P> pts;
  final hasQ = o['q'] is List;
  if (hasQ) {
    final x = _n(o['x']), y = _n(o['y']);
    pts = (o['q'] as List).map((a) => P(x + _n(a[0]), y + _n(a[1]))).toList();
  } else {
    final w = _n(o['w']), h = _n(o['h']), c = P(_n(o['x']) + w / 2, _n(o['y']) + h / 2), rot = _n(o['rot']);
    pts = const [P(-1, -1), P(1, -1), P(1, 1), P(-1, 1)].map((q) => P(q.x * w / 2, q.y * h / 2).rotated(rot) + c).toList();
  }
  final p = Plot(id, ly, pts, no: '${o['no'] ?? ''}')
    ..fill = _col(o['fill'])
    ..border = _col(o['border'])
    ..circleColor = _col(o['circle']);
  final s = o['s'];
  if (s is Map) {
    s.forEach((k, v) {
      if (k == 'a') {
        p.lab['a'] = '$v';
      } else if (!hasQ && k == 'w') {
        p.lab['e0'] = '$v';
        p.lab['e2'] = '$v';
      } else if (!hasQ && k == 'h') {
        p.lab['e1'] = '$v';
        p.lab['e3'] = '$v';
      } else if (RegExp(r'^e\d+$').hasMatch('$k')) {
        p.lab['$k'] = '$v';
      }
    });
  }
  return p;
}
