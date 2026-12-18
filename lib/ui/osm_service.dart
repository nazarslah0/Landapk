// تنزيل الشوارع من Overpass (OpenStreetMap). يحتاج صلاحية الإنترنت (تضيفها خطوة البناء).
import 'dart:convert';
import 'dart:io';

const _servers = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
];

Future<Map<String, dynamic>> fetchOverpass(String query) async {
  Object? last;
  for (final s in _servers) {
    final cl = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await cl.postUrl(Uri.parse(s)).timeout(const Duration(seconds: 15));
      req.headers.set('User-Agent', 'LandMap/1.0');
      req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      req.write('data=${Uri.encodeQueryComponent(query)}');
      final res = await req.close().timeout(const Duration(seconds: 40));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final body = await res.transform(utf8.decoder).join();
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (e) {
      last = e;
    } finally {
      cl.close(force: true);
    }
  }
  throw last ?? Exception('فشل الاتصال');
}
