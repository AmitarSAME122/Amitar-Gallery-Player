# گزارش اصلاح ناوبری Player، پیش‌پردازش تنبل و عملکرد رسانه

**پروژه:** AmitarGalleryPlayer  
**نسخهٔ برنامه:** `1.0.0+1`  
**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**مبنای کار:** آرشیو واقعی `AmitarGalleryPlayer_1.0.0+1_AutoHide_MobilePlaybackRepair_2026-12-14.zip` که در همین گفتگو بارگذاری شد.

## ۱. رفتار نهایی ناوبری

ناوبری فقط در مقصد Player فشرده و محوشونده است. سایر مقصدها از جمله آلبوم‌ها، گالری، زباله، تنظیمات و درباره‌ما همان ناوبری عادی را نگه می‌دارند.

| محیط/چیدمان | ناوبری Player | اندازهٔ حالت آشکار | زمان بی‌تعامل تا جمع‌شدن |
|---|---|---:|---:|
| موبایل و viewport فشرده | نوار پایین | ۵۰ واحد محتوای نوار؛ ۵۲ با حاشیه | ۷ ثانیه |
| موبایل افقی و کوتاه | نوار پایین فشرده | ۴۲ واحد | ۷ ثانیه |
| دسکتاپ و Web عریض | سایدبار کناری | rail به عرض ۶۲ واحد | ۵ ثانیه |

هنگام مخفی‌شدن، نوار پایین به handle باریک ۹ واحدی تبدیل می‌شود. سایدبار عریض با slide و opacity از لبه کنار می‌رود و ناحیهٔ باریک لبه/تعامل اشاره‌گر امکان آشکارسازی مجدد را حفظ می‌کند. لمس یا حرکت ماوس در صفحهٔ Player ناوبری را آشکار می‌کند. fullscreen ناوبری Shell را پنهان می‌کند. کنترل‌های داخلی Player تایمر مستقل دارند و پنل‌ها/منوهای باز می‌توانند آن کنترل‌ها را pin کنند؛ زمان‌بند ناوبری با زمان‌بند کنترل‌های رسانه یکی نیست.

## ۲. چرخهٔ عمر صفحه و لغو پیش‌پردازش

- `MainShell` همچنان `IndexedStack` را برای حفظ وضعیت صفحه‌ها نگه می‌دارد، اما فقط مقصد انتخاب‌شده `_PageWorkSession` فعال می‌گیرد.
- با جابه‌جایی مقصد، session قبلی لغو و session جدید ایجاد می‌شود.
- `TickerMode` و `ExcludeFocus` فعالیت و تمرکز صفحه‌های غیرفعال را محدود می‌کنند.
- `_Thumbnail`, `_PlayerImage` و `_AudioVisual` هنگام غیرفعال‌بودن صفحه، درخواست جدید فایل/thumbnail/artwork آغاز نمی‌کنند و `ImageProvider`، SVG decoder یا decode بایت cacheشده را در build صفحهٔ پنهان ایجاد نمی‌کنند.
- waiterهای صف که متعلق به session قبلی‌اند هنگام ناوبری حذف می‌شوند. فراخوانی native فایل‌سیستم یا decoder که قبلاً شروع شده ممکن است در API مربوطه لغوپذیر نباشد؛ در این حالت token صفحه پس از برگشت بررسی می‌شود و نتیجهٔ منقضی ذخیره یا به صفحهٔ جدید اعمال نمی‌شود.

**مرزبندی مهم:** اسکن سراسری کتابخانه برای شناسایی تغییر رسانه، یک فرایند جدا و metadata-only است؛ آن اسکن بایت فایل را برای thumbnail نمی‌خواند و تصویر/فریم تولید نمی‌کند. پیش‌نمایش بصری فقط از کارت‌های ساخته‌شده در viewport و cache extent صفحهٔ فعال درخواست می‌شود.

## ۳. سیاست صف پیش‌نمایش و اولویت پخش

Concurrency حداکثری در زمان بی‌پخش: Web یک worker، Android/iOS دو worker و دسکتاپ سه worker.

- پیش‌نمایش تصویر قابل‌مشاهده نسبت به استخراج فریم و artwork صوت اولویت دارد.
- هم‌زمان فقط یک کار decoder-heavy شامل استخراج فریم ویدیو/کاور صوت می‌تواند اجرا شود.
- از زمان بازشدن، پخش یا buffering ویدیو، همهٔ کارهای صف‌شدهٔ thumbnail، استخراج فریم و artwork صوت در همهٔ پلتفرم‌ها متوقف می‌شوند. نمایش مستقیم تصویر raster محلی از ImageProvider با cacheWidth محدود، مسیر lazy جداگانه‌ای است و وارد صف استخراج نمی‌شود.
- هنگام buffering یا background بودن برنامه تمام jobهای پیش‌نمایش متوقف می‌شوند.
- batchهای scan metadata هنگام فعال‌بودن ویدیو در نقطه‌های yield مکث می‌کنند تا I/O و CPU با decode/render رقابت نکنند.
- با پایان ویدیو یا رفع buffering، صف با اولویت‌های گفته‌شده دوباره فعال می‌شود.

این سیاست محافظه‌کارانه است: به‌محض بازشدن یا شروع پخش ویدیو، تمام jobهای صف‌شدهٔ پیش‌نمایش مکث می‌کنند. تصویر raster محلی که از قبل در viewport صفحهٔ فعال دیده می‌شود، با ImageProvider و `cacheWidth` به‌صورت lazy نمایش داده می‌شود و job استخراج thumbnail محسوب نمی‌شود.

## ۴. کاهش هزینهٔ تولید و نمایش پیش‌نمایش

- اسکن اولیهٔ PhotoManager و پوشه‌ها metadata-only است و thumbnail تولید نمی‌کند.
- تصاویر raster محلی از Flutter file ImageProvider با `cacheWidth: 420` استفاده می‌کنند تا decode به اندازهٔ مناسب کارت واگذار شود؛ مسیر عادی دیگر فایل کامل را به byte buffer جداگانه تبدیل و دوباره با `package:image` resize نمی‌کند.
- URLهای remote و Blob مرورگر از provider متناسب با همان منبع استفاده می‌کنند.
- SVG فقط در کارت صفحهٔ فعال render می‌شود.
- استخراج ویدیو/صوت در صف decoder-heavy محدود می‌شود؛ برای Web استخراج frame thumbnail ویدیو انجام نمی‌شود تا کل فایل ویدیو برای تولید کاور خوانده نشود.
- نتیجهٔ thumbnail در `_library` ذخیره می‌شود و projection مرتب‌شده و فهرست آلبوم موجود درجا به‌روزرسانی می‌شوند؛ تکمیل هر کارت باعث sort/group مجدد تمام کتابخانه نمی‌شود.
- ذخیرهٔ پایدار previewها debounce پنج‌ثانیه‌ای دارد و اعلان تغییر UI جداگانه debounce می‌شود.

## ۵. پخش ویدیو و حدود تضمین عملکرد

- `media_kit` در Player مشترک از `pitch: false` استفاده می‌کند تا rate واقعی صوت/تصویر از مسیر واحد `Player.setRate` کنترل شود.
- Hardware acceleration در `media_kit_video` فعال است. اولویت decoder در Android برابر `auto-safe` و در هدف‌های native دیگر `auto` است؛ Web از decoder داخلی مرورگر استفاده می‌کند.
- رویداد موقعیت پخش به `positionNotifier` مستقل ارسال می‌شود و برای هر tick کل `AppController.notifyListeners()` فراخوانی نمی‌شود.
- stage اصلی Player از blur زنده اجتناب می‌کند؛ transform و clip اضافی فقط در حالت zoom/pan فعال می‌شوند.

**محدودیت:** این تنظیمات تضمین‌کنندهٔ FPS مشخص روی تمام فایل‌ها/دستگاه‌ها نیستند. codec، profile، bit depth، HDR، وضوح، frame rate، GPU/decoder، حرارت دستگاه، سرعت منبع و پشتیبانی مرورگر/OS در نتیجه مؤثرند. پخش باید در Release/Profile روی سخت‌افزار واقعی سنجیده شود. وجود نام فرمت یا پسوند در کتابخانه به‌تنهایی تضمین decode یا export نیست؛ مرزها در `SUPPORTED_FORMATS.md` ثبت شده‌اند.

## ۶. لینک مخزن در درباره‌ما

متن URL مخزن GitHub به `fontSize: 9.5` واحد منطقی و `height: 1.12` تغییر کرده است؛ padding و ناحیهٔ لمس دکمه حفظ شده‌اند. عنوان بخش «مخزن پروژه» و سایر تایپوگرافی About تغییر نکرده‌اند.

## ۷. مرجع UX: Samsung Gallery و KMPlayer

راهنمای رسمی Samsung Galaxy برای پخش ویدیو، seek bar، قبلی/بعدی، سرعت پخش، نسبت تصویر، چرخش، playback lock، popup playback و gestureهای لبه برای روشنایی/صدا را مستند می‌کند. مستندات رسمی KMPlayer نیز روی Zoom & Move، سرعت‌های ۰٫۲۵× تا ۴×، زیرنویس، playlist و Quick Button تأکید دارد. این موارد برای بازبینی الگوی تعامل استفاده شده‌اند، نه به‌عنوان ادعای clone یا parity کامل با برنامه‌های اختصاصی سازنده:

- [Samsung — Galaxy video player user guide](https://images.samsung.com/is/content/samsung/assets/fr/support/warranty/refurbished-devices-information-warranty/z-fold-6-sm-f956b-ug-eu-uu-eng-rev-1-1-240814.pdf#page=82)
- [Samsung — Gallery help](https://www.samsung.com/us/support/answer/ANS10002535/)
- [KMPlayer — Mobile features](https://www.kmplayer.com/mobile)
- [KMPlayer — Official player site](https://player.kmplayer.com/)
- [PotPlayer — Official site](https://potplayer.tv/)
- [VLC — VideoLAN official feature page](https://images.videolan.org/vlc/download-winrt.html)

جزئیات ورودی و محدودیت پلتفرم در `PLAYER_ZOOM_AND_INPUT_GUIDE.md` و `PLAYER_ZOOM_AND_INPUT_GUIDE_FA.md` نگهداری می‌شوند.

## ۸. نتایج آزمون قابل‌تکرار

| بررسی | نتیجه |
|---|---:|
| Python source/tooling tests | ۳۴۴ اجرا |
| موفق | ۳۳۹ |
| skipped | ۵ |
| failed | صفر |
| `python tool/validate_source_contracts.py` | موفق؛ در حالت غیرسخت‌گیرانه |
| `python tool/check_release_version.py` | نسخهٔ `1.0.0+1` سازگار |
| `python -m py_compile tool/*.py` | موفق |
| `python tool/verify_source_checksums.py` | ۲۱۹ ورودی canonical تأیید |

۵ مورد skipped به lockfile resolveشده یا شرایط محیطی وابسته‌اند.

## ۹. محدودیت‌های build و انتشار

در محیط بسته‌بندی Flutter و Dart CLI نصب نبودند؛ بنابراین `dart format`، `flutter analyze --fatal-infos`، `flutter test`، buildهای واقعی Android/iOS/Windows/Linux/Web/macOS، آزمون لمسی روی دستگاه و benchmark فریم‌ریت اجرا نشده‌اند. این خروجی را باید بستهٔ سورس اصلاح‌شده با آزمون‌های tooling موفق دانست، نه تأیید نهایی build یا FPS روی شش پلتفرم.

در این snapshot پوشه‌های میزبان Linux، macOS و iOS داخل آرشیو نیستند و با `python tool/bootstrap_platforms.py` روی میزبان دارای Flutter SDK ساخته می‌شوند؛ این اسکریپت جایگزین نصب Xcode، Visual Studio، Android SDK یا toolchain سیستم‌عامل نیست. `pubspec.lock` نیز در آرشیو قابل‌انتقال وجود ندارد؛ پس از نصب Flutter، `flutter pub get` اجرا و lockfile تولیدشده بررسی و در Git ثبت شود.

CI/workflowها و راهنمای GitHub داخل پروژه هستند، اما در این مرحله چیزی به مخزن راه‌دور push نشده است. برنامه در این سورس local-first است؛ backend ابری/حساب سروری/همگام‌سازی ابری در آن پیاده‌سازی نشده و نباید به‌عنوان قابلیت موجود معرفی شود.

## ۱۰. دستورات بازبینی روی سیستم توسعه

```powershell
flutter pub get
python -m unittest discover -s tool -p 'test_*.py' -v
python tool/validate_source_contracts.py --require-resolved-editors
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
python tool/verify_source_checksums.py
```

برای ساخت بومی، از runner مناسب هر پلتفرم استفاده شود. روی Windows می‌توان `flutter build windows --release`، روی Linux `flutter build linux --release` و روی macOS `flutter build macos --release` اجرا کرد؛ iOS/macOS به macOS و Xcode نیاز دارند. Web با `flutter build web --release` و Android با `flutter build appbundle --release` یا `flutter build apk --release` ساخته می‌شوند.

## ۱۱. رفع تشخیص‌های Dart Analyzer گزارش‌شده در ۱۴ دسامبر

- بررسی‌های پس از `await` برای session nullable با `session?.isActive` انجام می‌شوند؛ بررسی هویت session و request token حفظ شده است تا نتیجهٔ artwork قدیمی روی رسانه/صفحهٔ جدید اعمال نشود.
- `const` نامعتبر پیرامون آیکون وابسته به `Theme.of(context)` حذف شد؛ آیکون همچنان رنگ زندهٔ `ColorScheme` را می‌گیرد.
- getter استفاده‌نشدهٔ `isPreprocessingPaused` و پارامتر اختیاریِ بدون callsite از `_SliderSetting` حذف شدند.
- `start!` غیرضروری در gesture مسیر تصویر حذف شد.
- سه `cacheExtent` با `scrollCacheExtent: ScrollCacheExtent.pixels(...)` جایگزین شدند؛ بودجهٔ cache بر حسب logical pixel ثابت مانده است. API جدید از Flutter 3.44 در دسترس است و پروژه حداقل Flutter 3.50.2 می‌خواهد.
- ثبت شناسهٔ سیستم از `setWindowsAppUserModelId` به API یکپارچهٔ `setAppId` منتقل شد؛ Windows از AUMID و Linux از MPRIS DesktopEntry/Identity استفاده می‌کنند. فراخوانی برای سایر targetها اجرا نمی‌شود.
- برای هر مورد آزمون رگرسیون متنی/قراردادی اضافه شده است. این آزمون‌ها جایگزین `flutter analyze` نیستند.

