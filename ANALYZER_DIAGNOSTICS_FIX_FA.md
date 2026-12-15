# گزارش اصلاح خطاهای Dart Analyzer — AmitarGalleryPlayer

**نسخه برنامه:** `1.0.0+1` (بدون تغییر نسخه)  
**تاریخ:** ۱۲ دسامبر ۲۰۲۶

## خطاهای کامپایل برطرف‌شده

### ۱. `Expected to find ']'` در `_TopHeader`

در لیست `children`، شاخهٔ موبایل با spread collection شروع می‌شد اما پیش از `else ...[]` بسته نشده بود. اکنون PopupMenuButton بسته می‌شود، سپس لیست موبایل با `]` بسته شده و شاخهٔ دسکتاپ در `else ...[]` قرار دارد. این دو خطای نحویِ گزارش‌شده و خطای closing-bracket آبشاری را هدف می‌گیرد.

### ۲. `map_value_type_not_assignable` در `AppLockService`

مقدار `method` از Secure Storage از نوع `String?` است. کد ابتدا آن را در برابر enum مجاز اعتبارسنجی می‌کند؛ سپس هنگام ساخت Map<String, String> آن را با `as String` محدود می‌کند. مسیر اعتبارسنجی و رفتار fail-closed برای رکورد خراب حفظ شده است.

## هشدارهای Analyzer برطرف‌شده

- `dead_code` و `dead_null_aware_expression`: ویژگی `AssetEntity.modifiedDateTime` در نسخهٔ API مورد استفاده غیرnullable است؛ دسترسی مستقیم جایگزین `?? asset.createDateTime` شد.
- `unnecessary_null_comparison`: خروجی `MediaObjectUrlBridge.create` از نوع `String` است؛ بررسی null حذف شد و اعتبارسنجی `blob:` حفظ شد.
- `unused_element_parameter`: helper خصوصی `_AlbumGroupAccordion` هیچ call-site نداشت و حذف شد.
- `unnecessary_underscores`: پارامترهای نادیده‌گرفته‌شدهٔ callback به wildcard `_` تغییر کردند.
- `use_build_context_synchronously`: پس از awaitهای بررسی اعتبار قفل، `context.mounted` بررسی می‌شود.
- `_showAboutQuickPanel` همچنان در مسیر دسکتاپ `_TopHeader` استفاده می‌شود؛ هشدار قبلی آن از خطای parse آبشاری ناشی می‌شد و باید پس از رفع syntax دوباره با Analyzer تأیید شود.

## Regression tests

`tool/test_analyzer_regressions.py` اکنون برای ساختار collection-if، نوع timestamp، خروجی Blob URL، Map سرویس قفل، mounted-check و wildcardها تست‌های منبع دارد.

نتیجهٔ تست ابزارها در محیط آماده‌سازی:

- ۲۴۶ تست اجرا شد.
- ۲۴۳ تست موفق بود.
- ۳ تست Skip شد.
- صفر شکست وجود داشت.
- ۱۸۹ ورودی manifest با SHA-256 تأیید شد.
- نسخهٔ `1.0.0+1` با tag `v1.0.0` سازگار است.

این‌ها تست‌های Python برای قراردادهای منبع و ابزارهای انتشار هستند؛ جایگزین کامپایل Dart نیستند.

## اعتبارسنجی الزامی در سیستم توسعه

Flutter و Dart CLI در محیط بسته‌بندی این خروجی موجود نبودند؛ بنابراین این بسته ادعا نمی‌کند `flutter analyze` یا `flutter test` در این محیط اجرا شده‌اند. پس از استخراج روی سیستم توسعه اجرا کن:

```bat
flutter pub get
dart format lib test
flutter analyze --fatal-infos
flutter test
```

برای Web، ابتدا میزبان را با اسکریپت Bootstrap بساز و سپس از ورودی استاندارد استفاده کن:

```bat
python tool\bootstrap_platforms.py
python tool\ensure_flutter_entrypoint.py
flutter pub get
flutter run -d chrome
flutter build web --release
```

`lib/main.dart` یک پل به `lib/AmitarGalleryPlayer.dart` است؛ سورس اصلی تغییر نام نداده و همان implementation باقی مانده است. ایجاد میزبان‌های iOS/macOS/Linux به Flutter SDK نیاز دارد؛ ساخت iOS و macOS به macOS و Xcode نیازمند است و Windows Desktop به Visual Studio C++ toolchain نیاز دارد.
