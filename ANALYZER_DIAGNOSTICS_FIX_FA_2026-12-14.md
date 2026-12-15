# اصلاح خطاها و هشدارهای Dart Analyzer — AmitarGalleryPlayer

**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**نسخه برنامه:** `1.0.0+1`  
**مبنای اصلاح:** سورس کامل آرشیو `AmitarGalleryPlayer_1.0.0+1_PlayerNavigation_LazyPreload_Repair_2026-12-14.zip` به‌همراه خطاهایی که کاربر در VS Code گزارش کرد.

## ۱. اصلاحات اعمال‌شده

| مورد گزارش‌شده | اصلاح در سورس | دلیل/اثر |
|---|---|---|
| `unchecked_use_of_nullable_value` در خطوط ۲۰۲۶۵ و ۲۰۲۷۷ | `session.isActive` به `session?.isActive` تبدیل شد | پس از `await` ممکن است `_pageSession` یا session ثبت‌شده null باشد؛ guard جدید به‌صورت امن انجام می‌شود. |
| `const_eval_method_invocation` در آیکون وضعیت صوت | `const` از `Center` حذف شد | رنگ آیکون از `Theme.of(context)` می‌آید و مقدار compile-time constant نیست. |
| `unused_element` برای `isPreprocessingPaused` | getter بلااستفاده حذف شد | هیچ callsite یا مصرف واقعی نداشت؛ حذف آن رفتار صف را تغییر نمی‌دهد. |
| `unnecessary_non_null_assertion` روی `start!` | به `start` تغییر کرد | flow analysis در همان شاخه non-null بودن مقدار را ثابت می‌کند. |
| `unused_element_parameter` برای `enabled` | پارامتر و فیلد `enabled` از `_SliderSetting` حذف شد | هیچ callsite مقدار `false` نمی‌داد؛ تمام sliderهای فعلی فعال هستند. |
| `deprecated_member_use` برای سه `cacheExtent` | به `scrollCacheExtent: ScrollCacheExtent.pixels(...)` تبدیل شد | API جدید Flutter مقدار و نوع واحد cache را صریح می‌کند؛ مقادیر قبلی logical-pixel حفظ شده‌اند. |
| `curly_braces_in_flow_control_structures` در guard صوت | `return` در بلوک صریح قرار گرفت | خوانایی و سازگاری با lint حفظ شد. |
| `deprecated_member_use` برای `setWindowsAppUserModelId` | به `setAppId` مهاجرت شد | API یکپارچهٔ افزونه برای Windows AUMID و Linux MPRIS DesktopEntry/Identity است. فراخوانی فقط روی Windows و Linux انجام می‌شود. |

## ۲. چرا `setAppId` انتخاب شد؟

Changelog رسمی `flutter_media_session`، متد `setAppId` را در نسخهٔ ۳٫۲٫۰ به‌عنوان API یکپارچه معرفی می‌کند و صراحتاً `setWindowsAppUserModelId` را منسوخ‌شده و جایگزین آن اعلام می‌کند. این تغییر علاوه بر رفع هشدار، ثبت هویت رسانه را برای Linux نیز پوشش می‌دهد.

## ۳. سازگاری ScrollCacheExtent

مهاجرت رسمی Flutter برای `cacheExtent` استفاده از `scrollCacheExtent` همراه `ScrollCacheExtent.pixels` یا `ScrollCacheExtent.viewport` است. در این پروژه هر سه مقدار قبلی بر حسب پیکسل منطقی تعریف شده بودند؛ به همین دلیل از `ScrollCacheExtent.pixels` استفاده شد و بودجه‌ها تغییر نکردند:

- فهرست: ۱۶۰/۲۸۰
- شبکه: ۱۸۰/۳۲۰
- کاشی‌ها: ۱۸۰/۳۲۰

حداقل Flutter پروژه `3.50.2` است؛ API جدید از Flutter 3.44 در stable موجود است.

## ۴. آزمون‌های رگرسیون

یک گروه تست جدید در `tool/test_analyzer_regressions.py` اضافه شد و قرارداد آزمون `tool/test_media_session_contract.py` و `tool/test_page_scoped_lazy_preprocessing.py` با API جدید هماهنگ شدند.

نتایج اجرا در محیط بسته‌بندی:

| بررسی | نتیجه |
|---|---:|
| `python -m unittest discover -s tool -p 'test_*.py'` | ۳۵۱ اجرا |
| موفق | ۳۴۶ |
| skipped | ۵ |
| failed | صفر |
| `python -m py_compile tool/*.py` | موفق |
| `python tool/validate_source_contracts.py` | موفق در حالت غیرسخت‌گیرانه |
| `python tool/verify_source_checksums.py` | ۲۲۰ ورودی SHA-256 تأیید |
| `python tool/check_release_version.py` | `1.0.0+1` سازگار |

پنج مورد skipped به شرایط محیطی/lockfile وابسته‌اند.

## ۵. اعتبارسنجی‌ای که هنوز اجرا نشده است

در محیط بسته‌بندی، Flutter و Dart CLI نصب نبودند. بنابراین موارد زیر اجرا نشده‌اند و نباید موفق فرض شوند:

```powershell
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

`pubspec.lock` عمداً در آرشیو قابل‌انتقال درج نشده است. پس از استخراج روی سیستم توسعه، ابتدا `flutter pub get` اجرا شود تا lockfile سازگار تولید شود؛ سپس دستورات فوق اجرا و lockfile در Git ثبت شود.

## ۶. دستورات بررسی در Windows / PowerShell

```powershell
cd "D:\New folder6\AmitarGalleryPlayer"
flutter pub get
python -m unittest discover -s tool -p 'test_*.py' -v
python tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
python tool/verify_source_checksums.py
```

این اصلاحات فقط diagnostics ذکرشده را هدف گرفته‌اند؛ منطق پخش، سیاست پیش‌بارگذاری تنبل، ناوبری و سایر بخش‌های برنامه عمداً بازنویسی نشده‌اند.
