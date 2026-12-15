# Dart diagnostics repair — 12 December 2026

## فارسی

این یادداشت خطاهای Analyzer گزارش‌شده برای نسخهٔ `1.0.0+1` را ثبت می‌کند.

| تشخیص | علت | اصلاح |
|---|---|---|
| `argument_type_not_assignable` در اسکن پوشه | مسیرهای تغییرکرده `String` بودند، اما `asyncExpand` در این نقطه `FileSystemEntity` می‌خواست. | یک generator از نوع `Stream<FileSystemEntity>` مسیرها را یکی‌یکی به stream فایل/پوشه تبدیل می‌کند. |
| `invalid_constant` در کنترل پخش | مقدار `dense` در پارامتر سازندهٔ ویجت `const` استفاده شده بود. | `const` از شکل Slider و فاصلهٔ دارای ارتفاع پویا برداشته شد. |
| `duplicate_named_argument` | `padding` و `iconSize` دو بار در `PopupMenuButton` ثبت شده بودند. | تعریف تکراری حذف و اندازهٔ واکنش‌گرا حفظ شد. |
| `unused_local_variable` | شمارندهٔ محلی `processed` فقط افزایش می‌یافت و هیچ خروجی مصرف‌کننده‌ای نداشت. | شمارندهٔ بی‌مصرف حذف شد؛ شمارندهٔ پیشرفت هر query حفظ شد. |
| `unnecessary_null_comparison` | `currentItem` در این محدوده از نوع non-nullable بود. | شرط غیرممکن حذف شد. |
| `prefer_function_declarations_over_variables` | callback با انتساب closure تعریف شده بود. | به تابع محلی نام‌دار تبدیل شد. |
| `curly_braces_in_flow_control_structures` | `return` بدون بلوک در شرط چندخطی قرار داشت. | بلوک صریح اضافه شد. |
| `use_null_aware_elements` | مقدار nullable با collection-if بررسی می‌شد. | عنصر null-aware در literal فهرست استفاده شد. |

آزمون‌های رگرسیون این اصلاحات در `tool/test_analyzer_regressions.py`، `tool/test_incremental_library_contract.py` و `tool/test_album_fullscreen_regressions.py` نگهداری می‌شوند.

## English

This note records the analyzer repairs made for release `1.0.0+1`.

| Diagnostic | Cause | Repair |
|---|---|---|
| `argument_type_not_assignable` in folder scanning | Changed paths were strings while `asyncExpand` at that call site required `FileSystemEntity` values. | A typed `Stream<FileSystemEntity>` async generator expands each changed path into file/directory entities. |
| `invalid_constant` in player controls | Runtime `dense` values were passed to `const` widget constructors. | Removed `const` from the slider shapes and variable-height spacer. |
| `duplicate_named_argument` | `padding` and `iconSize` were specified twice in a `PopupMenuButton`. | Removed duplicate declarations while retaining responsive sizing. |
| `unused_local_variable` | A local `processed` counter was incremented but never consumed. | Removed it; per-query progress counters remain. |
| `unnecessary_null_comparison` | `currentItem` is non-nullable in the affected scope. | Removed the impossible condition. |
| `prefer_function_declarations_over_variables` | The change callback was bound through a closure variable. | Replaced it with a named local function. |
| `curly_braces_in_flow_control_structures` | A return statement had no explicit block in a multiline condition. | Added the control-flow block. |
| `use_null_aware_elements` | A nullable value was guarded using a collection-if. | Used a null-aware collection element. |

Regression coverage lives in `tool/test_analyzer_regressions.py`, `tool/test_incremental_library_contract.py` and `tool/test_album_fullscreen_regressions.py`.

## Validation boundary / مرز اعتبارسنجی

- Python tooling tests: **259 run, 256 passed, 3 skipped, 0 failed**.
- Canonical source checksum manifest: **192 entries verified**.
- Release metadata: `1.0.0+1` verified.
- Flutter/Dart Analyzer, Flutter tests and native/Web builds were not run in the packaging environment because the Flutter and Dart CLIs are not installed there. Run `flutter pub get`, `flutter analyze --fatal-infos`, `flutter test`, and the requested platform build on a machine with the repository-pinned SDKs.
