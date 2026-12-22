// قراءة الأرقام المُدخلة: تقبل الأرقام العربية (١٢٣) والفارسية (۱۲۳) والفاصلة العشرية بأشكالها.

const _arabic = '٠١٢٣٤٥٦٧٨٩';
const _persian = '۰۱۲۳۴۵۶۷۸۹';

/// يحوّل الأرقام العربية والفارسية إلى 0-9 ويترك باقي النص كما هو.
String toAsciiDigits(String s) {
  final sb = StringBuffer();
  for (final ch in s.split('')) {
    var i = _arabic.indexOf(ch);
    if (i < 0) i = _persian.indexOf(ch);
    sb.write(i >= 0 ? '$i' : ch);
  }
  return sb.toString();
}

/// يحوّل 0-9 إلى أرقام عربية (لأسماء المشاريع).
String toArabicDigits(int n) => '$n'.split('').map((c) {
      final i = '0123456789'.indexOf(c);
      return i >= 0 ? _arabic[i] : c;
    }).join();

/// يكتب [n] بنفس نوع أرقام [sample] (عربية أو إنجليزية).
String formatLike(int n, String sample) => toAsciiDigits(sample) != sample ? toArabicDigits(n) : '$n';

/// يقرأ عدداً من نص المستخدم، أو null إن لم يكن عدداً صالحاً.
double? parseNum(String s) {
  final t = toAsciiDigits(s).trim().replaceAll('٬', '').replaceAll('٫', '.').replaceAll('،', '.').replaceAll(',', '.');
  final v = double.tryParse(t);
  return (v == null || !v.isFinite) ? null : v;
}
