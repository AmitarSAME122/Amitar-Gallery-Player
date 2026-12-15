# گزارش اصلاح خطای ScrollDirection — ۱۲ دسامبر ۲۰۲۶

## خطای گزارش‌شده

Dart Analyzer دو خطای `undefined_identifier` برای `ScrollDirection` در فایل `lib/AmitarGalleryPlayer.dart` و در منطق جمع‌شدن هدر گالری در حالت افقی موبایل گزارش می‌کرد.

## علت و اصلاح

نوع `ScrollDirection` از کتابخانهٔ Flutter Rendering ارائه می‌شود، اما فایل اصلی آن را به‌صورت صریح import نکرده بود. import محدود زیر به ورودی‌های فایل اضافه شد:

```dart
import 'package:flutter/rendering.dart' show ScrollDirection;
```

منطق قبلی دست‌نخورده باقی مانده است:

- `ScrollDirection.reverse`: هدر هنگام حرکت رو به پایین جمع می‌شود.
- `ScrollDirection.forward`: هدر هنگام حرکت رو به بالا دوباره نمایش داده می‌شود.
- رسیدن اسکرول به ابتدای محتوا نیز هدر را نمایش می‌دهد.

## پیشگیری از بازگشت خطا

یک آزمون رگرسیون در `tool/test_analyzer_regressions.py` اضافه شد که وجود import صریح و هر دو شاخهٔ forward/reverse را بررسی می‌کند.

## نتیجهٔ اعتبارسنجی

- مجموعهٔ آزمون‌های Python پروژه: **۲۶۴ آزمون اجرا شد؛ ۲۶۱ موفق، ۳ مورد Skip و صفر شکست**.
- مانیفست SHA-256 پس از تغییرات بازسازی شد: **۱۹۴ ورودی**.
- صحت همهٔ ورودی‌های مانیفست با ابزار اختصاصی پروژه قابل بررسی است.
- آرشیو ZIP خروجی با `unzip -t` بررسی می‌شود.

## محدودیت اعتبارسنجی

در محیط بسته‌بندی Flutter و Dart CLI نصب نبود؛ بنابراین `dart format`, `flutter analyze --fatal-infos`, `flutter test` و ساخت بومی پلتفرم‌ها در این محیط اجرا نشده‌اند. برای تأیید نهایی در محیط ویندوز توسعه، این دستورات را در ریشهٔ پروژه اجرا کنید:

```powershell
flutter pub get
dart format --output=none --set-exit-if-changed lib/AmitarGalleryPlayer.dart
flutter analyze --fatal-infos
flutter test
```

اگر `dart format` فایل را تغییر دهد، آن را با `dart format lib/AmitarGalleryPlayer.dart` اعمال و سپس `tool/update_source_checksums.py` را اجرا کنید.
