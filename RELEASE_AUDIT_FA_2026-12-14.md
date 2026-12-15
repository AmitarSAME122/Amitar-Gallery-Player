# گزارش ممیزی سرتاسری و وضعیت انتشار — AmitarGalleryPlayer

**تاریخ ممیزی:** ۱۴ دسامبر ۲۰۲۶  
**نسخهٔ سورس/برنامه:** `1.0.0+1`  
**مبنای بررسی:** سورس کامل بستهٔ `AmitarGalleryPlayer_1.0.0+1_VideoPlaybackZoomRepair_2026-12-14` به‌همراه اصلاحات ممیزی این نوبت  
**وضعیت:** Release Candidate از نظر سورس و ابزارهای Python؛ انتشار نهایی هنوز منوط به build بومی، تست دستگاهی، lockfile نهایی و امضای ناشر است.

## ۱. دامنهٔ ممیزی

سورس و تنظیمات در این حوزه‌ها بازبینی شدند: ورودی و مسیریابی ژست‌ها، زوم/پن تصویر و ویدیو، تغییر سرعت و چرخهٔ عمر Player، تمرکز صوتی پنجره‌های MDI، نشست رسانهٔ سیستم و callbackهای نسل‌دار، ذخیره‌سازی/قفل برنامه، تم و مقیاس متن/آیکون، دسترسی رسانه و اسکن افزایشی، وابستگی‌های بومی، ساخت و بسته‌بندی، GitHub Actions، checksumها و مستندات سازگاری.

## ۲. اصلاحات افزوده‌شده در ممیزی فعلی

### ساخت و وابستگی‌های بومی

- ساخت Linux و Windows دسکتاپ به معماری x86_64/AMD64 محدود شده است؛ بستهٔ FFmpeg Kit 3.0.0 برای Linux و Windows باینری ARM64 ارائه نمی‌کند. ابزار ساخت دیگر برای این هدف‌ها artifact با معماری نادرست تولید نمی‌کند.
- پیش‌بررسی Windows علاوه بر MSVC و Windows SDK، وجود مؤلفهٔ ATL را نیز می‌سنجد: `atlmfc/include/atlbase.h` و `atlmfc/lib/x64/atls.lib`. این مؤلفه برای پیاده‌سازی Windows افزونهٔ `flutter_secure_storage` ضروری است.
- اجرای `python tool/build.py all` در میزبان Windows، اگر ATL نصب نباشد، فقط هدف Windows را با پیام روشن رد می‌کند و هدف‌های Android/Web را ادامه می‌دهد. ساخت مستقیم `windows` در این وضعیت با خطای قابل‌فهم متوقف می‌شود.
- بستهٔ Debian وابستگی‌های runtime شامل GTK، libmpv، JSON-GLib و libsecret را اعلام می‌کند. اجرای قفل امن در Linux به یک Secret Service فعال مانند GNOME Keyring یا KWallet در نشست کاربر نیاز دارد.
- workflow Linux بسته‌های توسعهٔ `libsecret` و `libjson-glib` را نصب می‌کند.
- workflow اندروید در تگ انتشار، نبود هر یک از چهار Secret امضای ناشر را خطای قطعی می‌داند؛ کلید Debug فقط برای buildهای QA در شاخه/PR مجاز است.
- اسکریپت ساخت، سورس Dart را با `dart fix --apply` تغییر نمی‌دهد؛ قالب‌بندی فقط در حالت check-only اجرا می‌شود.

### ورودی و پخش

- پس از خاتمهٔ pinch دو انگشتی، انگشت باقی‌مانده می‌تواند pan تک‌انگشتی تصویر و ویدیو را ادامه دهد؛ این حرکت به seek یا volume تبدیل نمی‌شود.
- محدودهٔ drag تصویر در پنجره‌های MDI به‌صورت متقارن و وابسته به اندازهٔ viewport محاسبه می‌شود.
- منطق Playback Rate با `pitch: false` از مسیر واقعی `setRate` موتور استفاده می‌کند؛ رویدادهای rate قدیمی نمی‌توانند انتخاب جدید کاربر را بازنویسی کنند.
- debounce تنظیم اندازهٔ خروجی ویدیو از timer پیام‌های وضعیت جدا شده است تا بسته‌شدن پیام، resize ویدیو را لغو نکند.

### نشست رسانهٔ Windows

- برای نسخه‌های portable و Inno Setup، AUMID پایدار `com.amitar.AmitarGalleryPlayer` و نام نمایشی پیش از فعال‌سازی SMTC ثبت می‌شود.
- خطای ثبت AUMID به‌تنهایی مانع شروع پخش یا فعال‌سازی نشست نمی‌شود.

### زنجیرهٔ ابزار

- CI به Flutter 3.50.3 / Dart 3.14.3 ارتقا یافته است. حداقل سازگاری سورس همچنان Flutter 3.50.2 / Dart 3.14.2 است. Flutter 3.50.3 در changelog رسمی به‌عنوان patch پایدار با Dart 3.14.3 ثبت شده است.

## ۳. نتایج قابل‌تکرار در محیط ممیزی

| بررسی | نتیجه |
|---|---:|
| `python -m py_compile tool/*.py` | موفق |
| `python -m unittest discover -s tool -p 'test_*.py'` | ۳۲۴ اجرا، ۳۱۹ موفق، ۵ skipped، صفر شکست |
| `python tool/validate_source_contracts.py` | موفق در حالت غیرسخت‌گیرانه |
| `python tool/verify_source_checksums.py` | ۲۱۷ ورودی SHA-256 تأیید شد |
| `python tool/check_release_version.py` | `1.0.0+1` سازگار |
| ساخت آزمایشی DEB با `dpkg-deb` | تولید و استخراج آزمایشی موفق |
| CRC بستهٔ ZIP نهایی | پس از ساخت ZIP کنترل و تأیید می‌شود |

پنج آزمون skipped به lockfile resolve‌شده یا قابلیت‌های محیطی/سیستم‌عامل وابسته‌اند. حالت سخت‌گیرانهٔ `validate_source_contracts.py --require-resolved-editors` عمداً تا زمان اجرای `flutter pub get` روی SDK پشتیبانی‌شده تأیید نمی‌شود.

## ۴. ماتریس واقعی هدف‌ها و محدودیت‌ها

| هدف | مرز نسخه/معماری در سورس فعلی | پیش‌نیاز ساخت/اجرا | وضعیت بومی در این ممیزی |
|---|---|---|---|
| Android | API 24+؛ ABIهای پشتیبانی‌شدهٔ بستهٔ FFmpeg | JDK 21، Android SDK، Gradle/AGP pin و امضای ناشر برای Release | اجرا/ساخت بومی در این محیط انجام نشد |
| iOS | حداقل iOS 15 | macOS، Xcode، provisioning و signing برای IPA | میزبان iOS توسط bootstrap تولید می‌شود؛ build بومی اجرا نشد |
| Windows | Windows 10+، x86_64 | Visual Studio C++، Windows SDK، CMake/Ninja و ATL؛ Authenticode برای توزیع مطمئن | build بومی اجرا نشد؛ AUMID کدگذاری شده |
| macOS | حداقل macOS 12 در تنظیمات برنامه | macOS، Xcode، Developer ID و notarization برای توزیع عمومی | build بومی اجرا نشد |
| Linux | x86_64 | Clang، CMake، Ninja، GTK، libmpv، JSON-GLib، libsecret و Secret Service | بسته‌بندی DEB آزمایشی در محیط سازگار شد؛ build Flutter Linux اجرا نشد |
| Web | مرورگر مدرن و APIهای رسانه/ذخیره‌سازی سازگار | HTTPS/localhost برای APIهای امن؛ quota، CORS و کدک مرورگر | build Web بومی اجرا نشد |

پوشه‌های میزبان iOS/macOS/Linux در بستهٔ سورس به‌صورت generated host نیستند؛ `python tool/bootstrap_platforms.py` با Flutter SDK آن‌ها را می‌سازد و پیکربندی می‌کند. این اسکریپت نصب Xcode، Android SDK، Visual Studio، گواهی امضا یا toolchain سیستم را انجام نمی‌دهد.

## ۵. مواردی که هنوز مانع اعلام «آمادهٔ انتشار عمومی» هستند

1. در محیط بسته‌بندی Flutter و Dart نصب نبودند؛ بنابراین `dart format` واقعی، `flutter analyze --fatal-infos`، `flutter test` و buildهای Release بومی اجرا نشدند.
2. `pubspec.lock` داخل بسته قرار نگرفته است، چون نسخهٔ قدیمی موجود `stream_thumbnail 0.2.0` را resolve کرده بود، درحالی‌که سورس جدید به API نسخهٔ 0.3.0 نیاز دارد. روی سیستم توسعه باید `flutter pub get` اجرا و lockfile تازه commit شود.
3. پنج آزمون skipped هنوز باید با lockfile و runnerهای واقعی اجرا شوند.
4. تعاملات ماوس، لمس، ترک‌پد، نرخ فریم، A/V sync، اعلان و ادامهٔ پخش پس‌زمینه باید روی دستگاه‌های واقعی هر شش هدف تست شوند.
5. Android Release به چهار Secret امضای ناشر نیاز دارد. Windows Setup/portable unsigned است مگر ناشر آن را با Authenticode امضا کند. macOS unsigned/notarized نیست. iOS بدون signing/provisioning فقط archive بدون امضا می‌سازد، نه IPA قابل‌نصب.
6. این برنامه local-first است. در این سورس backend میزبانی‌شده، حساب ابری، سرویس API راه دور یا همگام‌سازی چنددستگاهی وجود ندارد؛ بنابراین آن قابلیت‌ها نباید به‌عنوان بخش موجود فول‌استک ادعا شوند.
7. Web از FFmpeg بومی برای تبدیل صوت/ویدیو پشتیبانی نمی‌کند؛ رمزگشایی ویدیو به کدک مرورگر/سیستم وابسته است.

## ۶. مراحل لازم روی سیستم توسعه پیش از ایجاد تگ Release

```powershell
python tool/bootstrap_platforms.py
flutter pub get
python tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
python tool/verify_source_checksums.py
```

پس از آن، روی runner مناسب هر سیستم‌عامل، هر شش target را در حالت Release بسازید. `python tool/build.py all` فقط targetهای قابل‌ساخت روی میزبان جاری را انتخاب می‌کند؛ جایگزین build matrix شش‌پلتفرمی نیست. تنها پس از موفقیت تمام jobها، آزمون دستگاهی، تأیید امضا و بازبینی artifactها، تگ `v1.0.0` ایجاد شود.

## ۷. معماری قفل و داده

قفل برنامه از PBKDF2-HMAC-SHA-256 با salt تصادفی و verifier ذخیره‌شده در Secure Storage استفاده می‌کند و پس از تلاش‌های ناموفق محدودیت نرخ دارد. این قفل دسترسی از رابط برنامه را محدود می‌کند؛ فایل‌های اصلی عکس/ویدیو/صوت را رمزگذاری نمی‌کند و جایگزین مجوزهای سیستم‌عامل یا رمزگذاری دیسک نیست.
