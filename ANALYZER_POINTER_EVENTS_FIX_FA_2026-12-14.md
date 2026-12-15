# گزارش رفع خطاهای Dart Analyzer — AmitarGalleryPlayer

**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**نسخهٔ برنامه:** `1.0.0+1`  
**فایل اصلی:** `lib/AmitarGalleryPlayer.dart`

## تشخیص و اصلاح

### ۱. نمادهای Pointer تعریف نشده بودند

پیاده‌سازی ورودی‌های ماوس، لمس و ترک‌پد از این نمادها استفاده می‌کرد، اما کتابخانهٔ تعریف‌کننده وارد نشده بود:

- `PointerDeviceKind`
- `kPrimaryButton`
- `PointerPanZoomStartEvent`
- `PointerPanZoomUpdateEvent`
- `PointerPanZoomEndEvent`
- `PointerSignalEvent`
- `PointerScrollEvent`

اصلاح: افزودن import صریح زیر در `lib/AmitarGalleryPlayer.dart`:

```dart
import 'package:flutter/gestures.dart';
```

این نمادها در کتابخانهٔ رسمی Flutter Gestures تعریف و مستند شده‌اند: [Flutter gestures library](https://api.flutter.dev/flutter/gestures/). این import، نوع‌ها و ثابت‌های موردنیاز را برای Dart Analyzer قابل‌شناسایی می‌کند.

هشدار `dead_code` روی شرط `event is! PointerScrollEvent` پیامد تشخیصی همان type نامعتبر بود؛ شرط لازم برای جداکردن wheel عادی از Ctrl/Command + wheel حفظ شده است.

### ۲. هشدارهای curly braces

برای guardهای زیر بلوک صریح اضافه شد، بدون تغییر منطق شرط:

- `bindSystemMediaSession` در فایل اصلی
- guard تک‌Pointer در مسیریاب ژست ویدیو
- guard بررسی نسل و Player در `_publishMetadata`
- guard بررسی نسل و Player در `_publishPlaybackState`

### ۳. آزمون رگرسیون

دو آزمون به `tool/test_analyzer_regressions.py` اضافه شد تا حضور import و نگارش بلوک‌های بازگشت زودهنگام را بررسی کند.

## نتایج اعتبارسنجی

| بررسی | نتیجه |
|---|---:|
| Python tooling tests | ۳۰۵ اجرا؛ ۳۰۰ موفق، ۵ skipped، صفر شکست |
| Source contract validation | موفق |
| Release version validation | `1.0.0+1` سازگار |
| Source SHA-256 manifest | ۲۱۲ فایل تأیید شد |

## مواردی که در این محیط اجرا نشدند

در محیط بسته‌بندی Flutter و Dart SDK نصب نیستند؛ بنابراین این موارد قابل ادعای اجرا/موفقیت نیستند و باید روی میزبان توسعه بررسی شوند:

```powershell
dart format lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

ساخت Native برای Android، Windows، Linux، iOS و macOS نیز نیازمند SDK و ابزارهای همان میزبان‌هاست. اسکریپت‌ها و GitHub Actions پروژه برای اجرای CI در محیط مناسب حفظ شده‌اند؛ این بسته به‌معنای اجرای واقعی همهٔ آن buildها نیست.

## اعمال اصلاح روی پروژهٔ ویندوز

ZIP را در پوشهٔ پروژه استخراج و فایل‌ها را جایگزین کن. فایل `pubspec.lock` محلی را نگه دار؛ این بسته آن را عمداً حذف نکرده/جایگزین نمی‌کند. سپس اجرا کن:

```powershell
cd "D:\New folder6\AmitarGalleryPlayer"
flutter pub get
dart format lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
python -m unittest discover -s tool -p 'test_*.py'
python tool/verify_source_checksums.py
```

اگر بعد از افزودن import، خطاهای همین نمادها باقی ماندند، احتمال دارد VS Code از Flutter SDK دیگری نسبت به ترمینال استفاده کند؛ در آن حالت مسیر Flutter SDK انتخاب‌شده در VS Code و خروجی `flutter --version` باید یکسان باشد.
