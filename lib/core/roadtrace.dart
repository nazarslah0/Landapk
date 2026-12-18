// استخراج محاور الشوارع آلياً من صورة خريطة شوارع:
// 1) قناع بلون الشارع  2) إغلاق الثقوب (أسماء الشوارع)  3) تنحيف (Zhang–Suen)  4) تتبّع الهيكل إلى خطوط  5) تبسيط.
// كله دوال نقية على مصفوفات بكسلات، فتعمل داخل compute بلا تجميد للواجهة.
import 'dart:math' as m;
import 'dart:typed_data';

/// قناع: 1 حيث لون البكسل قريب من (r,g,b) بفارق أقصاه tol في أي قناة.
Uint8List colorMask(Uint8List rgba, int w, int h, int r, int g, int b, int tol) {
  final o = Uint8List(w * h);
  for (int i = 0; i < w * h; i++) {
    final k = i * 4;
    if ((rgba[k] - r).abs() <= tol && (rgba[k + 1] - g).abs() <= tol && (rgba[k + 2] - b).abs() <= tol) o[i] = 1;
  }
  return o;
}

Uint8List _dilate(Uint8List a, int w, int h, int r) {
  final t = Uint8List(w * h), o = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (a[y * w + x] == 0) continue;
      final x0 = m.max(0, x - r), x1 = m.min(w - 1, x + r);
      for (int nx = x0; nx <= x1; nx++) {
        t[y * w + nx] = 1;
      }
    }
  }
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      if (t[y * w + x] == 0) continue;
      final y0 = m.max(0, y - r), y1 = m.min(h - 1, y + r);
      for (int ny = y0; ny <= y1; ny++) {
        o[ny * w + x] = 1;
      }
    }
  }
  return o;
}

Uint8List _invert(Uint8List a) {
  final o = Uint8List(a.length);
  for (int i = 0; i < a.length; i++) {
    o[i] = a[i] == 0 ? 1 : 0;
  }
  return o;
}

/// إغلاق مورفولوجي (تمدد ثم انكماش) لسدّ الثقوب الصغيرة، ثم تصفير الإطار.
Uint8List closeMask(Uint8List a, int w, int h, int r) {
  var o = a;
  if (r > 0) o = _invert(_dilate(_invert(_dilate(a, w, h, r)), w, h, r));
  o = Uint8List.fromList(o);
  for (int x = 0; x < w; x++) {
    o[x] = 0;
    o[(h - 1) * w + x] = 0;
  }
  for (int y = 0; y < h; y++) {
    o[y * w] = 0;
    o[y * w + w - 1] = 0;
  }
  return o;
}

/// تنحيف Zhang–Suen إلى هيكل بسماكة بكسل واحد.
Uint8List thinZS(Uint8List src, int w, int h) {
  final g = Uint8List.fromList(src);
  final del = Int32List(w * h);
  bool changed = true;
  while (changed) {
    changed = false;
    for (int step = 0; step < 2; step++) {
      int n = 0;
      for (int y = 1; y < h - 1; y++) {
        for (int x = 1; x < w - 1; x++) {
          final i = y * w + x;
          if (g[i] == 0) continue;
          final p2 = g[i - w], p3 = g[i - w + 1], p4 = g[i + 1], p5 = g[i + w + 1];
          final p6 = g[i + w], p7 = g[i + w - 1], p8 = g[i - 1], p9 = g[i - w - 1];
          final b = p2 + p3 + p4 + p5 + p6 + p7 + p8 + p9;
          if (b < 2 || b > 6) continue;
          int a = 0;
          if (p2 == 0 && p3 == 1) a++;
          if (p3 == 0 && p4 == 1) a++;
          if (p4 == 0 && p5 == 1) a++;
          if (p5 == 0 && p6 == 1) a++;
          if (p6 == 0 && p7 == 1) a++;
          if (p7 == 0 && p8 == 1) a++;
          if (p8 == 0 && p9 == 1) a++;
          if (p9 == 0 && p2 == 1) a++;
          if (a != 1) continue;
          if (step == 0) {
            if (p2 * p4 * p6 != 0 || p4 * p6 * p8 != 0) continue;
          } else {
            if (p2 * p4 * p8 != 0 || p2 * p6 * p8 != 0) continue;
          }
          del[n++] = i;
        }
      }
      for (int k = 0; k < n; k++) {
        g[del[k]] = 0;
      }
      if (n > 0) changed = true;
    }
  }
  return g;
}

const _dy = [-1, -1, 0, 1, 1, 1, 0, -1];
const _dx = [0, 1, 1, 1, 0, -1, -1, -1];

/// يتتبّع هيكلاً رفيعاً إلى خطوط (كل خط: [x0,y0,x1,y1,...] بالبكسل).
/// minLen أقل طول للخط، spur أقصى طول لفرع ميت يُحذف عند التقاطع.
List<List<double>> traceSkeleton(Uint8List g, int w, int h, {required double minLen, required double spur}) {
  final kind = Uint8List(w * h); // 1 عادي، 2 تقاطع
  for (int y = 1; y < h - 1; y++) {
    for (int x = 1; x < w - 1; x++) {
      final i = y * w + x;
      if (g[i] == 0) continue;
      int a = 0;
      for (int k = 0; k < 8; k++) {
        final c = g[(y + _dy[k]) * w + x + _dx[k]];
        final n = g[(y + _dy[(k + 1) % 8]) * w + x + _dx[(k + 1) % 8]];
        if (c == 0 && n == 1) a++;
      }
      kind[i] = a >= 3 ? 2 : 1;
    }
  }
  final vis = Uint8List(w * h);
  final out = <List<double>>[];

  List<int> near(int i, int want, bool unvisitedOnly) {
    final y = i ~/ w, x = i % w;
    final r = <int>[];
    for (int k = 0; k < 8; k++) {
      final ny = y + _dy[k], nx = x + _dx[k];
      if (ny < 0 || nx < 0 || ny >= h || nx >= w) continue;
      final j = ny * w + nx;
      if (kind[j] != want) continue;
      if (unvisitedOnly && vis[j] == 1) continue;
      r.add(j);
    }
    return r;
  }

  int man(int a, int b) => (a ~/ w - b ~/ w).abs() + (a % w - b % w).abs();
  int cheb(int a, int b) => m.max((a ~/ w - b ~/ w).abs(), (a % w - b % w).abs());

  bool walk(List<int> path) {
    var cur = path.last;
    while (true) {
      final cand = near(cur, 1, true);
      if (cand.isEmpty) break;
      final c0 = cur;
      cand.sort((p, q) => man(p, c0).compareTo(man(q, c0)));
      final nxt = cand.first;
      for (int k = 1; k < cand.length; k++) {
        if (cheb(cand[k], nxt) <= 1) vis[cand[k]] = 1;
      }
      vis[nxt] = 1;
      path.add(nxt);
      cur = nxt;
    }
    if (path.length > 1) {
      for (final q in near(cur, 2, false)) {
        if (q != path.first) {
          path.add(q);
          return true;
        }
      }
    }
    return false;
  }

  void emit(List<int> path, bool startJ, bool endJ) {
    double len = 0;
    for (int i = 0; i + 1 < path.length; i++) {
      final a = path[i], b = path[i + 1];
      final dx = (b % w - a % w).toDouble(), dy = (b ~/ w - a ~/ w).toDouble();
      len += m.sqrt(dx * dx + dy * dy);
    }
    if (len < minLen) return;
    if (startJ != endJ && len < spur) return; // فرع ميت قصير
    final f = <double>[];
    for (final p in path) {
      f.add((p % w) + .5);
      f.add((p ~/ w) + .5);
    }
    out.add(f);
  }

  // 1) من التقاطعات
  for (int j = 0; j < w * h; j++) {
    if (kind[j] != 2) continue;
    for (final q in near(j, 1, true)) {
      if (vis[q] == 1) continue;
      vis[q] = 1;
      final p = <int>[j, q];
      final ej = walk(p);
      emit(p, true, ej);
    }
  }
  // 2) من الأطراف
  for (int i = 0; i < w * h; i++) {
    if (kind[i] != 1 || vis[i] == 1) continue;
    int deg = 0;
    final y = i ~/ w, x = i % w;
    for (int k = 0; k < 8; k++) {
      if (g[(y + _dy[k]) * w + x + _dx[k]] == 1) deg++;
    }
    if (deg != 1) continue;
    vis[i] = 1;
    final p = <int>[i];
    final ej = walk(p);
    emit(p, false, ej);
  }
  // 3) ما تبقى (حلقات مغلقة)
  for (int i = 0; i < w * h; i++) {
    if (kind[i] != 1 || vis[i] == 1) continue;
    vis[i] = 1;
    final p = <int>[i];
    final ej = walk(p);
    if (p.length > 3 && cheb(p.last, p.first) <= 1) p.add(p.first);
    emit(p, false, ej);
  }
  return out;
}

/// تبسيط Douglas–Peucker (بلا تعاود) لخط مسطّح [x0,y0,x1,y1,...].
List<double> simplifyFlat(List<double> f, double tol) {
  final n = f.length ~/ 2;
  if (n < 3) return f;
  final keep = List<bool>.filled(n, false);
  keep[0] = true;
  keep[n - 1] = true;
  final st = <int>[0, n - 1];
  while (st.isNotEmpty) {
    final b = st.removeLast(), a = st.removeLast();
    final ax = f[2 * a], ay = f[2 * a + 1], bx = f[2 * b], by = f[2 * b + 1];
    final dx = bx - ax, dy = by - ay;
    final len = m.sqrt(dx * dx + dy * dy);
    double best = -1;
    int bi = -1;
    for (int i = a + 1; i < b; i++) {
      final px = f[2 * i] - ax, py = f[2 * i + 1] - ay;
      final d = len < 1e-9 ? m.sqrt(px * px + py * py) : (dx * py - dy * px).abs() / len;
      if (d > best) {
        best = d;
        bi = i;
      }
    }
    if (bi >= 0 && best > tol) {
      keep[bi] = true;
      st.addAll([a, bi, bi, b]);
    }
  }
  final o = <double>[];
  for (int i = 0; i < n; i++) {
    if (keep[i]) {
      o.add(f[2 * i]);
      o.add(f[2 * i + 1]);
    }
  }
  return o;
}

/// نقطة الدخول (تصلح لـ compute). المفاتيح: rgba,w,h,r,g,b,tol,close,minLen,spur,simp.
List<List<double>> extractRoadPolylines(Map<String, dynamic> a) {
  final w = a['w'] as int, h = a['h'] as int;
  final mask = colorMask(a['rgba'] as Uint8List, w, h, a['r'] as int, a['g'] as int, a['b'] as int, a['tol'] as int);
  final closed = closeMask(mask, w, h, a['close'] as int);
  final sk = thinZS(closed, w, h);
  final raw = traceSkeleton(sk, w, h, minLen: (a['minLen'] as num).toDouble(), spur: (a['spur'] as num).toDouble());
  final simp = (a['simp'] as num).toDouble();
  return raw.map((p) => simplifyFlat(p, simp)).toList();
}
