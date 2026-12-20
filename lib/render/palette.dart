// لوحة الألوان: فاتح / داكن / أبيض وأسود للطباعة، مع تخصيص المستخدم.
import 'dart:ui';

class Pal {
  final Color ws, paper, paperLine, plotF, plotB, stF, stB, swF, swB, text, sel, warn, grid, dim, circle, accent;

  /// ألوان النمط العاجي: بردورة (الشريط البرتقالي)، خط وسط الشارع، الذهبي للزخارف.
  final Color curb, roadLine, gold;
  const Pal({
    required this.ws,
    required this.paper,
    required this.paperLine,
    required this.plotF,
    required this.plotB,
    required this.stF,
    required this.stB,
    required this.swF,
    required this.swB,
    required this.text,
    required this.sel,
    required this.warn,
    required this.grid,
    required this.dim,
    required this.circle,
    required this.accent,
    this.curb = const Color(0xFFF4A71D),
    this.roadLine = const Color(0xFFF5F2EA),
    this.gold = const Color(0xFFB88A3E),
  });

  static const light = Pal(
    ws: Color(0xFFF3F5F7),
    paper: Color(0xFFFFFFFF),
    paperLine: Color(0xFF64748B),
    plotF: Color(0xFFDCE8F2),
    plotB: Color(0xFF173B5E),
    stF: Color(0xFFD6DADF),
    stB: Color(0xFF667085),
    swF: Color(0xFFB7C0C9),
    swB: Color(0xFF344054),
    text: Color(0xFF202B36),
    sel: Color(0xFFF59E0B),
    warn: Color(0xFFC2413B),
    grid: Color(0x14000000),
    dim: Color(0xFF0E7490),
    circle: Color(0xFFD32F2F),
    accent: Color(0xFF1D4ED8),
  );

  /// النمط العاجي: ورق عاجي، قطع كريمية بحدود زرقاء هندسية، أسفلت، رصيف طابوق.
  static const ivory = Pal(
    ws: Color(0xFFF3F5F7),
    paper: Color(0xFFFBF6E8),
    paperLine: Color(0xFF173B6E),
    plotF: Color(0xFFFBF0D2),
    plotB: Color(0xFF1B3A6B),
    stF: Color(0xFF3B3F47),
    stB: Color(0xFF2B2E35),
    swF: Color(0xFFDE9585),
    swB: Color(0xFFB77565),
    text: Color(0xFF1E2A3A),
    sel: Color(0xFFF59E0B),
    warn: Color(0xFFC2413B),
    grid: Color(0x14000000),
    dim: Color(0xFF1D45A0),
    circle: Color(0xFFD32F2F),
    accent: Color(0xFF1D4ED8),
  );

  static const dark = Pal(
    ws: Color(0xFF12161B),
    paper: Color(0xFF1C222A),
    paperLine: Color(0xFF8795A6),
    plotF: Color(0xFF28425A),
    plotB: Color(0xFF9CC3E6),
    stF: Color(0xFF3A414B),
    stB: Color(0xFF8A94A3),
    swF: Color(0xFF4B5563),
    swB: Color(0xFFB6C0CC),
    text: Color(0xFFE6EBF0),
    sel: Color(0xFFFBBF24),
    warn: Color(0xFFF87171),
    grid: Color(0x14FFFFFF),
    dim: Color(0xFF5CC8DD),
    circle: Color(0xFFFF6B6B),
    accent: Color(0xFF6EA0FF),
  );

  static const bw = Pal(
    ws: Color(0xFFFFFFFF),
    paper: Color(0xFFFFFFFF),
    paperLine: Color(0xFF000000),
    plotF: Color(0xFFFFFFFF),
    plotB: Color(0xFF000000),
    stF: Color(0xFFE6E6E6),
    stB: Color(0xFF000000),
    swF: Color(0xFFC8C8C8),
    swB: Color(0xFF000000),
    text: Color(0xFF000000),
    sel: Color(0xFF000000),
    warn: Color(0xFF000000),
    grid: Color(0x00000000),
    dim: Color(0xFF000000),
    circle: Color(0xFF000000),
    accent: Color(0xFF000000),
  );

  /// تخصيص المستخدم: مفاتيح plotF, plotB, stF, stB, swF, swB, text.
  Pal withOverrides(Map<String, int> o) {
    Color c(String k, Color d) => o.containsKey(k) ? Color(o[k]!) : d;
    return Pal(
      ws: ws,
      paper: c('paper', paper),
      paperLine: paperLine,
      plotF: c('plotF', plotF),
      plotB: c('plotB', plotB),
      stF: c('stF', stF),
      stB: c('stB', stB),
      swF: c('swF', swF),
      swB: c('swB', swB),
      text: c('text', text),
      sel: sel,
      warn: warn,
      grid: grid,
      dim: c('dim', dim),
      circle: circle,
      accent: accent,
      curb: c('curb', curb),
      roadLine: c('roadLine', roadLine),
      gold: gold,
    );
  }

  /// لون بالمفتاح (للشاشة التي تعرض/تعدّل الألوان).
  Color byKey(String k) => {
        'plotF': plotF,
        'plotB': plotB,
        'stF': stF,
        'stB': stB,
        'swF': swF,
        'swB': swB,
        'text': text,
        'paper': paper,
        'dim': dim,
        'curb': curb,
        'roadLine': roadLine,
      }[k]!;
}

const palKeys = {
  'plotF': 'تعبئة القطع',
  'plotB': 'حدود القطع',
  'stF': 'تعبئة الشوارع',
  'stB': 'حدود الشوارع',
  'swF': 'تعبئة الأرصفة',
  'swB': 'حدود الأرصفة',
  'text': 'النصوص',
  'paper': 'لون الورقة',
  'dim': 'أرقام الأبعاد',
  'curb': 'البردورة',
  'roadLine': 'خط وسط الشارع',
};

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
