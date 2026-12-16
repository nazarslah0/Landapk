// فهرس مكاني بشبكة خلايا منتظمة: بحث سريع عن العناصر القريبة دون فحص الكل.
import 'dart:math' as m;
import 'geom.dart';

class SpatialIndex<T> {
  final double cell;
  final Map<int, List<T>> _cells = {};
  int count = 0;
  SpatialIndex(this.cell) : assert(cell > 0);

  int _key(int ix, int iy) => ix * 73856093 ^ iy * 19349663;
  int _i(double v) => (v / cell).floor();

  void insert(T item, Box b) {
    final x0 = _i(b.x0), x1 = _i(b.x1), y0 = _i(b.y0), y1 = _i(b.y1);
    // حماية من صناديق ضخمة جداً: خزّنها في خلية عامة
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > 4096) {
      (_cells[0x7fffffff] ??= []).add(item);
      count++;
      return;
    }
    for (int x = x0; x <= x1; x++) {
      for (int y = y0; y <= y1; y++) {
        (_cells[_key(x, y)] ??= []).add(item);
      }
    }
    count++;
  }

  /// العناصر التي قد تقع داخل الصندوق (بدون تكرار).
  Set<T> query(Box b) {
    final out = <T>{};
    final x0 = _i(b.x0), x1 = _i(b.x1), y0 = _i(b.y0), y1 = _i(b.y1);
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > 4096) {
      for (final l in _cells.values) {
        out.addAll(l);
      }
      return out;
    }
    for (int x = x0; x <= x1; x++) {
      for (int y = y0; y <= y1; y++) {
        final l = _cells[_key(x, y)];
        if (l != null) out.addAll(l);
      }
    }
    final g = _cells[0x7fffffff];
    if (g != null) out.addAll(g);
    return out;
  }

  Set<T> near(P p, double r) => query(Box(p.x - r, p.y - r, p.x + r, p.y + r));
}

double cellFor(double tol) => m.max(tol * 4, 1e-3);
