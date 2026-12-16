# مخطط الأراضي — Land (تطبيق Flutter أصلي)

تطبيق هاتف أصلي بالكامل (Dart + Canvas) بلا WebView.

- النواة الهندسية: `lib/core` (دوال نقية قابلة للاختبار)
- الرسم: `lib/render` (CustomPainter + تصدير PNG/PDF)
- الواجهة: `lib/ui`
- الاختبارات: `flutter test`

البناء: ارفع المشروع إلى GitHub، وسيعمل `Actions → Android APK` (تحليل + اختبارات + بناء).
يفتح ملفات `.lmap` القديمة (v2) من نسخة WebView تلقائياً.
