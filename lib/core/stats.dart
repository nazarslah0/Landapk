// إحصائيات المخطط: عدد القطع والمساحات وتجميعها حسب المساحة.
import 'numbers.dart';
import 'project.dart';

class PlotStats {
  final int count;
  final double total, minA, maxA, avg;
  /// المساحة (مقرّبة لمتر مربع) -> عدد القطع.
  final Map<int, int> groups;
  final List<String> duplicates; // أرقام مكررة
  final List<String> mismatch; // قطع مساحتها المكتوبة تخالف الرسم
  PlotStats(this.count, this.total, this.minA, this.maxA, this.avg, this.groups, this.duplicates, [this.mismatch = const []]);
}

PlotStats plotStats(Project pr) {
  final areas = <double>[];
  final groups = <int, int>{};
  final seen = <String>{}, dup = <String>{};
  final mismatch = <String>[];
  for (final p in pr.plots) {
    if (!pr.live(p)) continue;
    final a = p.shownArea;
    areas.add(a);
    groups[a.round()] = (groups[a.round()] ?? 0) + 1;
    if (p.no.isNotEmpty && !seen.add(toAsciiDigits(p.no))) dup.add(p.no);
    // 8 مساحة مكتوبة يدوياً تخالف الرسم
    if ((a - p.area).abs() > .5) mismatch.add(p.no.isEmpty ? '—' : p.no);
  }
  if (areas.isEmpty) return PlotStats(0, 0, 0, 0, 0, {}, []);
  double t = 0, mn = areas.first, mx = areas.first;
  for (final a in areas) {
    t += a;
    if (a < mn) mn = a;
    if (a > mx) mx = a;
  }
  final keys = groups.keys.toList()..sort((a, b) => groups[b]!.compareTo(groups[a]!));
  return PlotStats(areas.length, t, mn, mx, t / areas.length, {for (final k in keys) k: groups[k]!}, dup.toList()..sort(), mismatch);
}
