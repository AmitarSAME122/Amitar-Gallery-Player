# گزارش پیاده‌سازی و اعتبارسنجی — AmitarGalleryPlayer

**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**نسخهٔ برنامه:** 1.0.0+1  
**مبنای اصلاح:** `AmitarGalleryPlayer_1.0.0_PlayerZoomPan_2026-12-13.zip`

## تغییرات اعمال‌شده در این بسته

### نمایشگر تصویر و ویدیو

- pinch دو انگشتی از مسیر تشخیص swipe تک‌انگشتی جدا شده است؛ شروع gesture چندلمسی اجازه نمی‌دهد ناخواسته به رسانهٔ قبلی/بعدی برویم.
- `InteractiveViewer` مالک واحد زوم و pan تصویر است؛ شنوندهٔ pointer خام فقط مختصات لازم برای دوبارلمس را ثبت می‌کند و وارد رقابت Gesture Arena نمی‌شود.
- جابه‌جایی تصویر زوم‌شده در محور افقی و عمودی محدود به محدودهٔ viewport است. تغییر زوم دکمه‌ای/صفحه‌کلید موقعیت فعلی را حفظ می‌کند.
- منطق زوم و pan ویدیو با notifierهای جداگانه نگه داشته شده تا جابه‌جایی قاب، کل shell برنامه را بازسازی نکند.
- راهنمای فارسی و انگلیسی gesture، کلیدهای میانبر و مالکیت gesture در پروژه به‌روزرسانی شده‌اند.

### فضای چندپنجره‌ای صوت

- نوع صوت نیز به مسیر MDI اضافه شده است.
- هر پنجرهٔ صوتی Player مستقل، timeline، play/pause، پرش ۱۰ ثانیه‌ای و انتخاب سرعت مستقل دارد.
- تنها پنجره‌ای که audio focus را در اختیار دارد با صدای قابل‌شنیدن پخش می‌شود؛ پنجره‌های دیگر بی‌صدا هستند. این‌ها پنجره‌های داخلی برنامه‌اند، نه پنجره‌های بومی جداگانهٔ سیستم‌عامل.

### مقیاس متن و آیکون

- مقیاس ترجیحی برنامه با `TextScaler` پلتفرم ترکیب شده و بدون حذف مقیاس دسترس‌پذیری سیستم اعمال می‌شود.
- `IconTheme` و `PrimaryIconTheme` از text scaling پیروی می‌کنند تا نسبت متن و آیکون حفظ شود.
- محدودهٔ تنظیم اندازهٔ متن بر اساس گروه پلتفرم محدود می‌شود و تغییر تنظیم در MediaQuery ریشهٔ برنامه منتشر می‌شود.

### مستندات و بسته‌بندی

- README فارسی/انگلیسی، راهنمای زوم و ورودی و manifest هش‌های منبع به‌روزرسانی شده‌اند.
- مجوز اجرایی `android/gradlew` در snapshot اصلاح شده است.
- workflowهای CI و اسکریپت‌های موجود bootstrap/build برای ساخت hostهای Flutter و buildهای پلتفرمی در ZIP حفظ شده‌اند.
- بخش About نیز مطابق قابلیت‌های MDI و مقیاس تایپوگرافی اصلاح‌شده در سورس به‌روز است.

## اعتبارسنجی انجام‌شده

| بررسی | نتیجه |
|---|---|
| `python3 -m unittest discover -s tool -p 'test_*.py' -q` | ۲۸۹ آزمون موفق، ۳ مورد Skip، بدون شکست |
| `python3 tool/verify_source_checksums.py` | ۲۰۳ ورودی SHA-256 معتبر |
| `python3 tool/validate_source_contracts.py` | موفق |
| `python3 tool/check_release_version.py` | نسخهٔ 1.0.0+1 سازگار |
| `python3 -m py_compile tool/*.py` | موفق |
| CRC آرشیو ورودی | سالم |

## مواردی که هنوز نباید تکمیل‌شده تلقی شوند

### اعلان و Media Session سیستم‌عامل

این snapshot هنوز یکپارچه‌سازی اجرایی Media Session/اعلان سیستم‌عامل ندارد. بنابراین کنترل از اعلان Android، صفحهٔ قفل iOS، Windows SMTC، macOS Now Playing، Linux MPRIS و Web Media Session در این بسته فعال نشده و ادامهٔ پخش در پس‌زمینه تضمین نمی‌شود.

افزونهٔ `flutter_media_session` نسخهٔ 3.3.1 اکنون در `MediaSessionCoordinator` به Player اصلی/پنجرهٔ دارای تمرکز صوتی متصل است و فراداده، وضعیت پخش و فرمان‌های راه‌دور را همگام می‌کند. مدیریت نشست با صف lifecycle و شناسهٔ نسل محافظت شده است. Android 13 به بعد هنگام فعال‌سازی نشست برای مجوز اعلان درخواست می‌دهد؛ iOS از `UIBackgroundModes=audio` و AVAudioSession استفاده می‌کند. محل و شکل نمایش بنر/اعلان را سیستم‌عامل و تنظیمات کاربر تعیین می‌کنند؛ Web نیز به پشتیبانی مرورگر و عمر صفحه محدود است. build و اجرای native هر هدف هنوز نیازمند CI/SDK همان پلتفرم است.

من پچ موجود برای Media Session را روی این مبنا اعمال نکردم، چون `patch --dry-run` نشان داد ۱۰ مورد از ۲۹ هانک با snapshot حاضر سازگار نیستند و فایل bridge مورد انتظار در این ZIP وجود ندارد. اعمال مستقیم آن ریسک خراب‌کردن فایل اصلی را داشت.

### وابستگی‌ها و pubspec.lock

اعتبارسنجی سخت‌گیرانهٔ lockfile هنوز سه مورد را گزارش می‌کند:

1. `material_ui` در lock برابر 1.11.1 است، در حالی که `pubspec.yaml` حداقل 1.13.0 می‌خواهد.
2. رکورد حل‌شدهٔ `pro_image_editor` در lockfile وجود ندارد.
3. رکورد حل‌شدهٔ `ffmpeg_kit_flutter_new_full` در lockfile وجود ندارد.

این موارد فقط با `flutter pub get` و resolver واقعی Dart/Flutter باید بازسازی شوند؛ نسخه یا checksum وابستگی‌ها به‌صورت دستی جعل نشده است.

### ساخت بومی شش‌سکویی

در محیط بسته‌بندی حاضر، دستورهای `flutter` و `dart` نصب نیستند؛ در نتیجه `dart format`، `flutter analyze`، `flutter test` و build بومی Android/iOS/Linux/macOS/Windows/Web اجرا نشده‌اند. ZIP مبنا همهٔ hostهای بومی را در خود نداشت؛ اسکریپت `tool/bootstrap_platforms.py` و workflowهای GitHub برای تولید hostها و build در محیط‌های دارای SDK نگه داشته شده‌اند. تولید host با موفقیت روی ماشین توسعه و build/sign هر پلتفرم هنوز لازم است.

### وضعیت مخزن GitHub

شاخهٔ `Amitar` در مخزن متصل در commit `8823e7da8e1e94afb03c758d5f2e2f2484824b6f` به tree خالی اشاره می‌کند. تاریخچهٔ آن شاخه شامل حذف پوشه‌های اصلی `lib/`, `android/`, `ios/`, `linux/`, `macos/`, `web/`, `windows/`, `tool/` و سپس حذف `pubspec.yaml` و `pubspec.lock` است. در این بسته تغییری روی GitHub push نشده و شاخهٔ آنلاین بدون بازیابی کنترل‌شده بازنویسی نشده است.

## دستورهای لازم روی محیط توسعهٔ Flutter

از ریشهٔ پروژه اجرا کنید:

```powershell
python tool\bootstrap_platforms.py
flutter pub get
python tool\validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
python tool\verify_source_checksums.py
```

سپس buildهای واقعی را روی runnerهای مناسب هر سیستم‌عامل انجام دهید؛ iOS به macOS و Xcode نیاز دارد و نسخه‌های امضاشده به گواهی و تنظیمات انتشار متعلق به توسعه‌دهنده نیاز دارند. برای خروجی‌های محلی از `python tool\build.py --help` و راهنمای `BUILD_GUIDE_FA.md` استفاده کنید.

## جمع‌بندی

این بسته اصلاحات gesture، نمایش، MDI صوتی و مقیاس متن/آیکون را به همراه تست‌های Python و مستندات تحویل می‌دهد؛ اما به‌دلیل یکپارچه‌نبودن Media Session، مغایرت lockfile، نبود Flutter/Dart SDK در محیط ساخت و خالی‌بودن شاخهٔ آنلاین GitHub، **نباید آن را build نهاییِ تأییدشده برای انتشار شش‌سکویی یا نسخهٔ دارای اعلان سیستم‌عامل معرفی کرد.**
