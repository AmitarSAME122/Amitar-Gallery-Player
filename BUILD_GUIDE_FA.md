# راهنمای توسعه و ساخت

## زنجیرهٔ ابزار

حداقل SDK پشتیبانی‌شده Flutter 3.50.2 / Dart 3.14.2 است؛ CI برای buildهای فعلی روی آخرین patch پایدارِ بررسی‌شده، Flutter 3.50.3 / Dart 3.14.3 قفل شده است. ساخت Android از JDK 21، Android Gradle Plugin 9.3.1، Gradle 9.5.0 و JVM target برابر 21 استفاده می‌کند. Kotlin داخلی AGP 9 فعال است (`android.builtInKotlin=true`) و پلاگین قدیمی Kotlin در سطح اپ اعمال نمی‌شود. فایل‌های پروژه `JAVA_HOME` سراسری، PATH ویندوز یا تنظیمات کاربری VS Code را تغییر نمی‌دهند.

برای ساخت Android، یک توزیع JDK 21 نصب و در صورت شناسایی Runtime دیگر توسط Flutter آن را انتخاب کنید:

```bash
flutter config --jdk-dir "/path/to/jdk-21"
flutter doctor -v
```

در Windows مسیر پوشهٔ JDK 21 نصب‌شده را به‌جای مقدار نمونه قرار دهید. این فرمان انتخاب Java برای Android در Flutter را تنظیم می‌کند؛ ترمینال Java جداگانه نمی‌سازد و PowerShell/CMD را جایگزین نمی‌کند.

## اجرای اولیه

```bash
python3 tool/bootstrap_platforms.py
flutter pub get
dart run flutter_launcher_icons
python3 tool/verify_platform_icons.py
```

در Windows اگر `python3` ثبت نشده است از `python` استفاده کنید. `bootstrap_platforms.py` پوشه‌های میزبان هدف‌های پشتیبانی‌شدهٔ Flutter را ایجاد می‌کند، metadata/مجوزهای پلتفرم را اعمال می‌کند و Gradle Wrapper را با checksum دریافت و اعتبارسنجی می‌کند. مسیرهای محلی SDK تولیدشده در Git نادیده گرفته می‌شوند.

## اعتبارسنجی

```bash
python3 -m unittest discover -s tool -p 'test_*.py' -v
python3 tool/check_release_version.py
flutter pub get
python3 tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
```

پیش از اعتبارسنجی سخت‌گیرانهٔ قرارداد سورس، `flutter pub get` را اجرا کنید. هنگام به‌روزرسانی وابستگی‌ها، `pubspec.lock` تولیدشده را commit کنید. بررسی قالب‌بندی و فرمان‌های ساخت، quick-fix خودکار روی سورس اعمال نمی‌کنند. ابزار ساخت اکنون قالب‌بندی را فقط بررسی می‌کند و در صورت نیاز به تغییر فایل‌های Dart خطا می‌دهد؛ فایل‌ها را بی‌اجازه بازنویسی نمی‌کند.

## هدف‌های ساخت

```bash
python3 tool/build.py android
python3 tool/build.py web
flutter build windows
python3 tool/build.py linux
python3 tool/build.py macos
python3 tool/build.py ios
```

فرمان `python3 tool/build.py all` هدف‌های قابل‌ساخت روی میزبان جاری را انتخاب می‌کند. Android به JDK 21 نیاز دارد. ساخت دسکتاپ Windows به میزبان x86_64، workload توسعهٔ C++ در Visual Studio، Windows SDK و مؤلفهٔ C++ ATL موردنیاز ذخیره‌سازی امن ویندوز (`atlstr.h`، `atlbase.h` و `atls.lib` نسخهٔ x64) نیاز دارد؛ برای نصب مؤلفه فرمان `powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\ensure_windows_atl.ps1 -InstallATL` را اجرا کنید. باینری بومی FFmpeg این پروژه x64 است. ساخت Linux فقط x86_64 است و به Clang، CMake، Ninja، GTK، D-Bus، libmpv، JSON-GLib و بسته‌های توسعه/اجرای libsecret نیاز دارد. نشست Linux باید پیاده‌ساز Secret Service مانند GNOME Keyring یا KWallet فعال داشته باشد تا ذخیره‌سازی امن قفل برنامه کار کند. هدف‌های Apple به macOS و Xcode نیاز دارند. انتشار iOS علاوه بر این‌ها به گواهی امضا و provisioning profile معتبر نیاز دارد.

تمام فرمان‌های استاندارد Run/Build از `lib/main.dart` استفاده می‌کنند؛ این فایل فقط یک پل پایدار به `lib/AmitarGalleryPlayer.dart` است و نام و محتوای سورس اصلی را تغییر نمی‌دهد. ابزار ساخت در صورت مشاهدهٔ دموی پیش‌فرض Flutter، پل را دوباره ایجاد می‌کند. ابزار ساخت، نسخهٔ اصلی Java انتخاب‌شده و checksum فایل Gradle Wrapper را پیش از اجرای Gradle بررسی می‌کند. خروجی‌ها و manifestهای SHA-256 در `dist/` قرار می‌گیرند.

اگر قبلاً `flutter create .` اجرا شده و صفحهٔ Flutter Demo نمایش داده می‌شود، از ریشهٔ پروژه اجرا کنید:

```bat
python tool/ensure_flutter_entrypoint.py
flutter pub get
flutter run -d chrome
flutter build web --release
```

برای ساخت Windows Desktop به Visual Studio 2022 یا Build Tools با workload «Desktop development with C++»، MSVC x64/x86، Windows SDK، CMake، Ninja و مؤلفهٔ C++ ATL نیاز است. ATL را با `tool/ensure_windows_atl.ps1` بررسی/نصب کنید. سپس از ریشهٔ پروژه `flutter build windows` را اجرا کنید. در مرحلهٔ CMake `INSTALL` ابتدا بستهٔ پرتابل `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Portable.zip` از کل Release bundle ساخته می‌شود؛ سپس در صورت در دسترس بودن کامپایلر خط فرمان Inno Setup 6/7 (`ISCC.exe`)، نصب‌کنندهٔ `dist/AmitarGalleryPlayer-1.0.0-Windows-x64-Setup.exe` نیز ساخته خواهد شد. نبودن Inno Setup یا شکست کامپایل نصب‌کننده، ساخت Flutter و ZIP پرتابل را متوقف نمی‌کند. گزارش نصب‌کننده در `build/windows/installer/installer-build.log` ذخیره می‌شود. آیکون Runner و Setup از یک فایل ICO واقعی چنداندازه با فریم‌های 16، 24، 32، 48، 64، 128 و 256 پیکسل استفاده می‌کنند.

## شبکه و Mirror بسته‌ها

اگر رجیستری قابل‌دسترسی نیست، از endpoint معتبر و مخصوص همان اکوسیستم استفاده کنید. Flutter/Dart دو آدرس مستقل دارند: `PUB_HOSTED_URL` برای Pub و `FLUTTER_STORAGE_BASE_URL` برای artifactهای SDK/engine Flutter. راهنمای [Package mirrors](PACKAGE_MIRRORS.md) و [آینه‌های بسته](PACKAGE_MIRRORS_FA.md) را ببینید. متغیر Mirror شخصی یا token رجیستری را commit نکنید.

در دریافت وابستگی Android، Maven Central، مخزن Maven گوگل و Gradle Plugin Portal سه مخزن مستقل‌اند. مخزن‌های رسمی fallback حفظ شده‌اند و می‌توان با متغیر اختیاری HTTPS یعنی `AMITAR_GOOGLE_MAVEN_MIRROR` آدرس Mirror Google Maven را جایگزین کرد.

## CI

GitHub Actions قالب‌بندی Dart را بدون بازنویسی فایل‌ها بررسی می‌کند، ابزارهای Python و قراردادهای سورس، تحلیل Flutter و تست‌ها را اجرا می‌کند و سپس Linux/Android/Web، Windows و Apple را روی Runner مناسب می‌سازد. تمام jobهای پلتفرم از lockfile دقیق تولیدشده در job کیفیت استفاده می‌کنند. پس از موفقیت تمام buildهای شاخه، یک job محدودشدهٔ ربات lockfile حل‌شده را ثبت و manifest checksum را به‌روز می‌کند؛ سورس Dart را خودکار قالب‌بندی یا quick-fix نمی‌کند. تگ انتشار به Secretهای امضای ناشر Android نیاز دارد؛ خروجی Apple تا زمان پیکربندی امضای ناشر و notarization صرفاً artifact اعتبارسنجی بدون امضا است.


## ساخت نصب‌کنندهٔ Windows با فرمان استاندارد Flutter

هوک Release ابتدا ZIP پرتابل را ایجاد و اعتبارسنجی می‌کند و سپس به‌صورت اختیاری کامپایلر خط فرمان Inno Setup را اجرا می‌کند. مسیر نصب Inno Setup 7 در `C:/Program Files/Inno Setup 7/ISCC.exe` شناسایی می‌شود؛ `ISIDE.exe` محیط گرافیکی است و برای کامپایل خودکار استفاده نمی‌شود. امکان تعیین مسیر دلخواه با `-DAGP_ISCC_EXECUTABLE=<مسیر کامل>` نیز وجود دارد. فقط `flutter build windows` را اجرا کنید؛ ZIP پرتابل خروجی پایه است و Setup در صورت موفقیت کامپایلر به آن اضافه می‌شود. گزارش کامل در `build/windows/installer/installer-build.log` ذخیره می‌شود.

## پیش‌نیازهای پیش‌نمایش native

پکیج `stream_thumbnail` از Android، iOS، macOS، Windows، Linux و Web پشتیبانی می‌کند. در نسخه‌های Windows N/KN ممکن است Windows Media Feature Pack برای decode ویدیو لازم باشد. ساخت native در Linux به بسته‌های توسعهٔ FFmpeg و libwebp نیاز دارد؛ تولید فریم ویدیو نیز به وجود FFmpeg/runtime محلی وابسته است. استخراج tag صوت در Linux به TagLib (در Debian/Ubuntu بستهٔ `libtag1-dev`) نیاز دارد. در Web استخراج کاور صوت محدود به تصویر تعبیه‌شدهٔ MP3 ID3 APIC و FLAC PICTURE است؛ برای ساخت پیش‌نمایش، رسانهٔ remote به‌صورت کامل دانلود نمی‌شود.
