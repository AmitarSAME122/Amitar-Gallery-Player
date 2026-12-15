# راهنمای دوزبانه‌سازی و RTL/LTR

برنامه از فارسی (`fa_IR`) و انگلیسی (`en_US`) پشتیبانی می‌کند. زبان پیش‌فرض فارسی و چیدمان آن RTL است؛ انگلیسی با LTR نمایش داده می‌شود. تغییر زبان در هدر و صفحهٔ تنظیمات به یک مقدار مشترک در `AppController` متصل است.

## کنترل پخش رسانه

متن ابزارهای اختصاصی تصویر، ویدیو و صوت جداگانه ترجمه می‌شود. کنترل‌های مشترک پخش و کتابخانه فقط در صفحه‌ها و رسانه‌های سازگار نمایش داده می‌شوند.

## قواعد لازم

۱. برای متن‌های قابل‌مشاهده، پیام وضعیت، خطا، tooltip و دیالوگ از `AppController.t(persian, english)` استفاده کنید.
۲. قطعه‌های جمله را به‌صورت زبان‌محور به هم نچسبانید؛ کل جمله ترجمه شود تا ترتیب واژه‌ها و نشانه‌گذاری درست بماند.
۳. از `Directionality` مبتنی بر زبان جاری استفاده کنید. جهت آیکون و خط زمان را آگاهانه انتخاب کنید؛ همهٔ timelineهای تصویری نباید با جهت متن برعکس شوند.
۴. برای چیدمان از `EdgeInsetsDirectional`، `AlignmentDirectional`، `TextAlign.start/end` و الگوهای ناوبری جهت‌دار استفاده کنید.
۵. کنترل‌های فقط‌آیکونی باید در هر دو زبان tooltip یا semantic label داشته باشند.
۶. شناسه‌ها، مسیر فایل، نام کدک، URL و flagهای CLI تغییر نکنند؛ فقط توضیح پیرامون آن‌ها ترجمه شود.
۷. برچسب‌های بلند فارسی و انگلیسی را در نمایشگر باریک و عریض آزمایش کنید تا بریده یا سرریز نشوند.

## اتصال localization در Flutter

ویجت‌های Material و `MaterialApp` برنامه از `package:material_ui/material_ui.dart` وارد می‌شوند. `GlobalMaterialLocalizations.delegates` ترجمه‌های Material، Widgets و Cupertino را برای `fa_IR` و `en_US` فراهم می‌کند و bridge سراسری ریشه از زیرشاخه‌های افزونه‌های قدیمی پشتیبانی می‌کند. بستهٔ جدید Material را با delegateهای قدیمی یا import قدیمی ویجت‌های داخلی ترکیب نکنید.

## مهاجرت Material در Flutter 3.50+ و سازگاری چندسکویی

تمام ویجت‌های Material خود برنامه، `MaterialApp`، `ThemeData` و نوع‌های localization باید از `package:material_ui/material_ui.dart` بیایند. برای پوستهٔ اصلی برنامه، `package:flutter/material.dart` را هم‌زمان با delegateهای `GlobalMaterialLocalizations` از `material_ui` وارد نکنید؛ این دو کتابخانه نوع‌های مستقل دارند. در چنین وضعی ممکن است `PopupMenuButton` قدیمی با وجود تعریف ظاهری delegateها همچنان خطای `No MaterialLocalizations found` بدهد.

برخی افزونه‌ها و زیرصفحه‌های ویرایشگر هنوز ممکن است از Material قدیمی SDK استفاده کنند. به همین دلیل `MaterialApp.builder` در ریشه، کل زیرشاخهٔ Navigator را با `MaterialUiCompatibilityBridge` پوشش می‌دهد. این bridge در سطح برنامه است تا routeها، دیالوگ‌ها، منوهای Popup و overlayهای افزونه‌ها در Web، Android، iOS، Windows، Linux و macOS به `ThemeData` و `MaterialLocalizations` متناظر دسترسی داشته باشند. delegateهای `GlobalMaterialLocalizations.delegates` و localeهای `fa_IR` و `en_US` باید هم در ریشهٔ اصلی و هم در صفحهٔ خطای شروع برنامه ثبت شوند. delegateهای قدیمی Material از `flutter_localizations` را با delegateهای `material_ui` ترکیب نکنید.

تست رگرسیون در `test/material_localizations_test.dart` دو مسیر را می‌سنجد: ویجت‌های جدید Material و ویجت‌های قدیمی افزونه‌ها زیر bridge سراسری. bridge فقط وقتی حذف شود که تمام وابستگی‌های قدیمی به `material_ui` مهاجرت کرده باشند.

## کلید تنظیم سطح بصری

کلید پایدار ذخیره‌سازی نوع سطح بصری `agp.surface` است؛ عنوان نمایشی آن ترجمه می‌شود، اما مقدار enum ذخیره‌شده مستقل از زبان باقی می‌ماند.

## چک‌لیست بازبینی

- تغییر زبان در هدر تمام تب‌ها، منوها، دیالوگ‌ها و ابزارهای شناور پخش را به‌روز می‌کند.
- کنترل زبان در تنظیمات همان مقدار مشترک را نشان می‌دهد.
- فارسی RTL و انگلیسی LTR است.
- snackbar، خطا، tooltip، حالت خالی، پنجرهٔ خروجی و صفحهٔ درباره دوزبانه‌اند.
- عدد، مدت‌زمان، اندازهٔ فایل و نام کدک در هر دو جهت خوانا می‌مانند.
