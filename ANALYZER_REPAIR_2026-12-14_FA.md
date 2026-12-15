# گزارش اصلاح خطاهای وابستگی و Dart Analyzer — ۱۴ دسامبر ۲۰۲۶

## نسخهٔ وابستگی مبنا

طبق خروجی واقعی `flutter pub get` و `flutter pub upgrade --major-versions` که کاربر ارائه کرد:

- `stream_thumbnail`: از `0.2.0` به `0.3.0`
- `pro_image_editor`: `14.33.0`
- `material_ui`: `1.13.0`
- `ffmpeg_kit_flutter_new_full`: `3.0.0`
- `hive_ce`: `2.25.0`
- `cupertino_ui`: `1.1.8`
- `http`: `1.7.0`
- `http_parser`: `4.1.3`
- `petitparser`: `7.3.0`
- `stream_thumbnail` 0.3.0 وابستگی `pool 1.5.3` را نیز وارد می‌کند.

نسخه‌های بالاتری که `pub outdated` به‌عنوان Latest نشان داده، الزاماً قابل resolve نیستند. این اصلاح عمداً constraintهای نامرتبط را بی‌دلیل بالا نمی‌برد.

## خطاهای اصلاح‌شده

### 1. `missing_required_argument` و `undefined_named_parameter` در استخراج thumbnail ویدیو

نسخهٔ 0.3.0 پارامترهای رشته‌ای `video`، `videos` و `headers` را حذف کرده و به‌جای آن `source` / `sources` نوع‌دار می‌گیرد. فراخوانی قدیمی:

```dart
StreamThumbnail.thumbnailData(video: source, ...)
```

به این قرارداد مهاجرت داده شد:

```dart
StreamThumbnail.thumbnailData(
  source: thumbnailSource,
  imageFormat: StreamThumbnailFormat.jpeg,
  maxWidth: _thumbnailWidth,
  quality: 72,
  timeMs: 900,
)
```

نگاشت ورودی‌ها:

- `http` و `https` → `StreamThumbnailSource.network(uri)`
- `blob:` در Web → `StreamThumbnailSource.file(blobUrl)`
- مسیر محلی → `StreamThumbnailSource.file(path)`
- `file:` → ابتدا تبدیل به مسیر محلی و سپس منبع فایل
- `content:` → خواندن bytes مجاز و نوشتن فایل موقت محدودشده؛ پس از decode حذف می‌شود
- `photo-manager://` → فقط توسط PhotoManager مدیریت می‌شود و به decoder فایل داده نمی‌شود

### 2. `deprecated_member_use` برای `MaterialUiCompatibilityBridge`

این API توسط Flutter عمداً deprecated شده است؛ جایگزین عمومیِ آماده‌ای برای bridge وجود ندارد تا وقتی که وابستگی‌های legacy (از جمله subtree ویرایشگر تصویر) از `package:flutter/material.dart` مهاجرت کنند. مستند رسمی Flutter استفاده از bridge را در دورهٔ گذار و ignore موضعی deprecation توصیه می‌کند. بنابراین bridge حذف نشده تا خطای runtime در `ThemeData` و `MaterialLocalizations` ایجاد نشود؛ suppress فقط در دو مرز استفاده اعمال شده است.

### 3. `unnecessary_brace_in_string_interps`

`'${value}×'` به `'$value×'` تبدیل شد؛ چون نویسهٔ پس از شناسه، بخشی از نام متغیر نیست.

## فایل lock

خروجی متن کنسول نشان می‌دهد کاربر lockfile را روی دستگاه خودش resolve کرده، اما خود فایل تازهٔ `pubspec.lock` به‌صورت پیوست ارائه نشده است. برای جلوگیری از جایگزین‌کردن lockfile صحیح کاربر با نسخهٔ قدیمی بستهٔ قبلی، این ZIP فایل `pubspec.lock` را عمداً شامل نمی‌شود. هنگام استخراج روی پروژهٔ فعلی، lockfile تازهٔ کاربر را نگه دارید. برای نصب مستقل از پوشهٔ جدید، `flutter pub get` را اجرا و فایل حاصل را commit کنید.

## نتایج اعتبارسنجی در محیط بسته‌بندی

- `python -m unittest discover -s tool -p 'test_*.py'`: **۲۹۲ آزمون؛ ۲۸۹ موفق، ۳ مورد Skip، صفر شکست**.
- `python tool/validate_source_contracts.py`: موفق؛ قراردادهای سورس، file picker، صف، ناوبری، ویرایشگر و پلتفرم.
- `python tool/verify_source_checksums.py`: موفق؛ **۲۰۶ ورودی canonical SHA-256** تأیید شد.
- `python tool/check_release_version.py`: موفق؛ نسخهٔ `1.0.0+1` سازگار.
- `python -m py_compile tool/*.py`: موفق.
- `patch --dry-run -p1`: همهٔ ۱۱ فایل تغییر‌یافته/جدید به‌درستی روی snapshot مبنا تطبیق شدند.
- ZIP overlay: CRC موفق و SHA-256 sidecar منطبق.

## محدودیت اعتبارسنجی

در محیط بسته‌بندی حاضر Flutter/Dart CLI نصب نیست؛ بنابراین `dart format`، `flutter analyze --fatal-infos`، `flutter test` و build بومی شش پلتفرم اجرا نشده‌اند. موفقیت تست‌های Python معادل موفقیت Dart Analyzer نیست. همچنین فایل واقعی `pubspec.lock` جدیدی که روی سیستم کاربر ساخته شده، به‌صورت فایل در گفتگو پیوست نشده است؛ به همین دلیل `--require-resolved-editors` روی همان lockfile اجرا نشده و ZIP عمداً lock قدیمی را جایگزین نمی‌کند. پس از اعمال overlay، فرمان `flutter pub get` و سپس validator سخت‌گیرانه را روی پروژهٔ دارای lockfile جدید اجرا کنید.

## فرمان‌های بررسی روی دستگاه توسعه

```powershell
flutter pub get
python -m unittest discover -s tool -p 'test_*.py'
python tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
dart analyze --fatal-infos
flutter test --reporter expanded
python tool/verify_source_checksums.py
```
