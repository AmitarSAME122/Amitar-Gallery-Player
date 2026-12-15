# گزارش اصلاح مرز کامپایل Web و ممیزی انتشار — AmitarGalleryPlayer

**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**نسخهٔ برنامه:** `1.0.0+1`  
**مبنای اصلاح:** سورس واقعی آخرین آرشیو `AmitarGalleryPlayer_1.0.0+1_FinalOptimizationAudit_2026-12-14` به‌علاوهٔ اصلاحات Web compile این نوبت.

## ۱. خطاهای واقعی Chrome و علت آن‌ها

### `NativePlayer.getProperty` در Web

`NativePlayer` یک backend اختصاصی libmpv در هدف‌های native است. در Web، `media_kit` کلاس stub دیگری را انتخاب می‌کند که متد libmpv `getProperty` ندارد. قرار دادن فراخوانی این متد در فایل اصلی مشترک باعث می‌شود کامپایل Web هم به API اختصاصی native وابسته شود.

**اصلاح:**
- `lib/services/playback_diagnostics_io.dart` فقط در محیط `dart.library.io` انتخاب می‌شود و propertyهای MPV را به‌صورت best-effort می‌خواند.
- `lib/services/playback_diagnostics_stub.dart` برای Web انتخاب می‌شود؛ نوع مشترک `Player` را می‌پذیرد و فقط وضعیت کلی مرورگر را گزارش می‌کند.
- فایل اصلی دیگر `NativePlayer` یا `getProperty` را reference نمی‌کند.
- شکست یا نبود property تشخیصی هیچ‌گاه پخش رسانه را متوقف نمی‌کند.

### ناسازگاری `File` برای `SvgPicture.file`

کد از `universal_io` برای نوع `File` استفاده می‌کرد، درحالی‌که stub وب `flutter_svg` نوع File متفاوتی دارد. دو نوع هم‌نام ولی مستقل را نمی‌توان به یک API مشترک تحویل داد.

**اصلاح:**
- SVG محلی به‌صورت stream با سقف سخت ۸ MiB خوانده می‌شود.
- خواندن فقط بعد از فعال‌بودن session صفحه آغاز می‌شود.
- نمایش با `SvgPicture.memory(Uint8List)` انجام می‌شود و دیگر به API `SvgPicture.file` وابسته نیست.
- در Web مسیر local filesystem غیرفعال است و رسانه از مسیر مرورگر بارگذاری می‌شود.
- اگر فایل از حد مجاز بزرگ‌تر یا خراب باشد، placeholder نمایش داده می‌شود؛ صفحه یا کتابخانه crash نمی‌کند.

## ۲. بهینه‌سازی حافظهٔ پیش‌نمایش

سه Map مربوط به تصویر، فریم و کاور صوت اکنون فقط Futureهای درحال‌اجرا را برای deduplicate کردن درخواست‌های هم‌زمان نگه می‌دارند. پس از موفقیت یا شکست job، Future از Map حذف می‌شود؛ cache پایدار بایت‌های محدود پیش‌نمایش در رکورد کتابخانه باقی می‌ماند. حذف با بررسی هویت Future انجام می‌شود تا callback یک job قدیمی، Future جدیدی را که با همان کلید ثبت شده پاک نکند.

در زمان بازشدن/پخش/buffering ویدیو، کارهای جدید صف thumbnail، استخراج فریم و artwork صوت متوقف می‌شوند. تصاویر raster محلی که در viewport صفحهٔ فعال دیده می‌شوند، همچنان از مسیر مستقیم و lazy `ImageProvider` بارگذاری می‌شوند؛ این مسیر با استخراج پیش‌نمایش صف‌شده متفاوت است. تغییر صفحه، waiterهای قبلی را حذف می‌کند و نتیجهٔ دیررس عملیات native را با session token کنار می‌گذارد.

## ۳. مستندات و قرارداد فرمت‌ها

- فهرست ۶۵ پسوند تصویر، ۳۹ پسوند ویدیو/stream و ۴۰ پسوند صوت/playlist از classifier واقعی سورس استخراج و در `SUPPORTED_FORMATS.md` و `SUPPORTED_FORMATS_FA.md` همسان شده‌اند.
- پنج پسوند زیرنویس خارجی انتخاب‌گر (`srt`, `ass`, `ssa`, `vtt`, `sub`) با هر دو سند تطبیق داده شده‌اند.
- اسناد میان تشخیص پسوند، decode پیش‌نمایش، پخش، ویرایش و export فرق می‌گذارند؛ پسوند شناخته‌شده تضمین decode نیست.
- مقایسهٔ Samsung Gallery/Studio، KMPlayer، PotPlayer و VLC فقط مرجع تجربهٔ کاربری/قابلیت است و ادعای feature parity یا برابری کدک‌ها نیست.
- لینک مخزن در صفحهٔ درباره با فونت ۹٫۵ واحد منطقی و ارتفاع خط ۱٫۱۲ یکدست شده؛ hit target و padding آن کوچک نشده است.

## ۴. کنترل‌های انتشار و ممیزی سورس

- جست‌وجوی TODO/FIXME/XXX/UnimplementedError در سورس، تست‌ها و اسناد اجرا شد؛ مورد بازی‌مانده‌ای در این الگوها پیدا نشد.
- در `AmitarGalleryPlayer.dart`، `dart:io`، `dart:html`، `NativePlayer` و `getProperty` به‌صورت مستقیم import/reference نمی‌شوند؛ وابستگی‌های native از آداپتورهای conditional جدا شده‌اند.
- هیچ `pubspec.lock`، `local.properties`، `key.properties`، keystore یا فایل `.env` در سورس بسته‌بندی‌شده وجود ندارد.
- workflowها، اسکریپت‌های ابزار و مستندات فارسی/انگلیسی در آرشیو باقی مانده‌اند.

## ۵. نتایج آزمون‌های قابل اجرا

| بررسی | نتیجه |
|---|---:|
| Python tooling tests | ۳۵۹ اجرا |
| موفق | ۳۵۴ |
| skipped | ۵ |
| failed | صفر |
| `python -m py_compile tool/*.py` | موفق |
| `python tool/validate_source_contracts.py` | موفق، حالت non-strict |
| `python tool/check_release_version.py` | نسخهٔ `1.0.0+1` سازگار |
| `python tool/verify_source_checksums.py` | ۲۲۷ ورودی canonical تأیید |
| ZIP CRC | تمام entryها تأیید |

پنج skipped: دو آزمون مخصوص Windows، دو آزمون وابسته به `pubspec.lock` حل‌شده و یک آزمون نیازمند Git index هستند. `pubspec.lock` عمداً در ZIP نیست تا lockfile محلی کاربر بازنویسی نشود.

## ۶. مواردی که در این محیط قابل تأیید نبودند

در محیط بسته‌بندی `flutter` و `dart` نصب نیستند. بنابراین موارد زیر در این نوبت اجرا نشده‌اند:

- `dart format --output=none --set-exit-if-changed lib test`
- `flutter analyze --fatal-infos`
- `flutter test --reporter expanded`
- `flutter run -d chrome` و `flutter build web --release`
- build بومی Android، iOS، Windows، Linux و macOS
- آزمون decoder/FPS، ورودی ماوس و چندلمسی روی دستگاه واقعی

به همین دلیل این بسته «سورس اصلاح‌شده با آزمون‌های Python موفق و مرزهای Web پوشش‌داده‌شده» است؛ این نتایج را نباید با اجرای واقعی Chrome یا تأیید release شش‌پلتفرمی یکی دانست.

## ۷. فرمان‌های تأیید روی Windows/VS Code

```powershell
flutter pub get
python tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter run -d chrome
flutter build web --release
python tool/verify_source_checksums.py
```

برای targetهای native، build باید روی runner مربوط به سیستم‌عامل انجام شود؛ build iOS/macOS به macOS و Xcode نیاز دارد. اجرای Chrome با `flutter run -d chrome` آزمون واقعی نهایی برای دو خطای گزارش‌شده است.

## ۸. مرز محصول

این برنامه local-first است؛ Hive CE و SharedPreferences ذخیره‌سازی محلی را فراهم می‌کنند. Backend میزبانی‌شده، حساب ابری و همگام‌سازی سروری در این نسخه وجود ندارد و نباید به‌عنوان قابلیت فول‌استک ابری معرفی شود.
