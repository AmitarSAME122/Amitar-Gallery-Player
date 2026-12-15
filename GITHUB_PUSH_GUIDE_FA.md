# راهنمای امن جایگزینی سورس در GitHub — نسخهٔ 1.0.0

این راه، Git عادی و GitHub را به کار می‌گیرد و به FlutterGo وابسته نیست. ابزار همگام‌سازی پروژه فقط working tree را به snapshot معتبر تبدیل و فایل‌های قدیمیِ trackشده را از index حذف می‌کند؛ خودش commit، push یا force-push انجام نمی‌دهد.

## ۱. کلون و ساخت شاخهٔ پشتیبان/به‌روزرسانی

PowerShell را باز کنید و مخزن را در مسیر دلخواه کلون کنید:

```powershell
git clone --branch Amitar --single-branch https://github.com/AmitarSAME122/Amitar-Gallery-Player.git
cd Amitar-Gallery-Player
git status --short
git switch -c backup/Amitar-before-1.0.0-refresh
git switch -c refresh/AmitarGalleryPlayer-1.0.0
```

اگر شاخهٔ پشتیبان از قبل وجود دارد، نام یکتا انتخاب کنید. پیش از اجرای ابزار، working tree باید تمیز باشد.

## ۲. استخراج و پیش‌نمایش جایگزینی

ZIP را **بیرون از پوشهٔ clone** در یک مسیر دلخواه استخراج کنید. سپس مسیرها را در متغیرهای زیر قرار دهید:

```powershell
$SourceRoot = (Resolve-Path "<path-to-extracted-AmitarGalleryPlayer>").Path
$RepoRoot = (Get-Location).Path
```

ابتدا dry-run اجرا کنید:

```powershell
python (Join-Path $SourceRoot "tool/apply_release_snapshot.py") `
  --source $SourceRoot `
  --repo-root $RepoRoot
```

این مرحله هیچ فایلی را تغییر نمی‌دهد. فهرست فایل‌های قدیمی که از شاخه حذف می‌شوند را بررسی کنید.

## ۳. اعمال snapshot کامل

پس از اطمینان از اینکه شاخهٔ پشتیبان ساخته شده و مسیرها درست‌اند، همان دستور را با `--apply` اجرا کنید:

```powershell
python (Join-Path $SourceRoot "tool/apply_release_snapshot.py") `
  --source $SourceRoot `
  --repo-root $RepoRoot `
  --apply
```

ابزار موارد زیر را انجام می‌دهد:

- قبل از تغییر، وجود پروژهٔ Git، شاخهٔ فعال، تمیزبودن working tree، نسخه و manifest هش را بررسی می‌کند.
- `.git` را حفظ می‌کند و فایل‌های snapshot را کپی می‌کند.
- فایل‌های قدیمیِ trackشده که در snapshot جدید وجود ندارند را از Git index حذف می‌کند؛ از جمله cacheها و فایل‌های تولیدشده‌ای که قبلاً اشتباهاً track شده‌اند.
- `android/local.properties`، `android/key.properties`، `key.properties` و `keystore.properties` موجود را روی همان رایانه حفظ می‌کند ولی آن‌ها را از Git index خارج می‌کند.
- پس از کپی، نسخه و checksum را دوباره بررسی و تغییرات را stage می‌کند.

هیچ‌یک از کلیدهای امضا یا مسیر SDK نباید در commit قرار بگیرند.

## ۴. تست و push شاخهٔ به‌روزرسانی

```powershell
python tool\bootstrap_platforms.py --require-gradle-wrapper
python tool\run_sdk.py flutter pub get
python tool\run_sdk.py dart format lib test
python tool\run_sdk.py flutter analyze --fatal-infos
python tool\run_sdk.py flutter test --reporter expanded
python tool\validate_source_contracts.py --require-resolved-editors
python tool\check_release_version.py --tag v1.0.0
python tool\verify_source_checksums.py
git diff --cached --stat
git status --short
```

تغییرات stage‌شده را بررسی کنید. سپس:

```powershell
git commit -m "fix: complete AmitarGalleryPlayer 1.0.0 player and web playback"
git push -u origin refresh/AmitarGalleryPlayer-1.0.0
```

از GitHub یک Pull Request از `refresh/AmitarGalleryPlayer-1.0.0` به `Amitar` باز کنید. تا زمانی که CI همان commit سبز نشده، PR را merge نکنید. برای انتشار مستقیم force-push استفاده نکنید.


## ۵. انتشار کنترل‌شده با یک فرمان

برای اجرای همین روند بدون FlutterGo، اسکریپت PowerShell زیر در بسته قرار دارد. ZIP را خارج از clone استخراج کنید، سپس PowerShell را در پوشهٔ سورس اجرا کنید:

```powershell
.\tool\publish_release_branch.ps1 -RepoRoot $RepoRoot -Publish
```

اجرای بدون `-Publish` فقط شاخهٔ به‌روزرسانی می‌سازد، snapshot را اعمال می‌کند و `pub get`، قالب‌بندی، analyzer، تست‌ها و اعتبارسنجی strict را انجام می‌دهد؛ commit یا push نمی‌کند و تغییرات را stageشده باقی می‌گذارد. در این حالت اسکریپت را دوباره اجرا نکنید؛ پس از بازبینی `git status` و diff، فرمان‌های commit و push که اسکریپت چاپ می‌کند را اجرا کنید. اگر آمادهٔ انتشار هستید، `-Publish` را از همان اجرای اولیه اضافه کنید تا پس از موفقیت همهٔ بررسی‌ها commit و push به شاخهٔ جداگانه انجام شود و در صورت نصب بودن GitHub CLI، Pull Request هم ساخته شود. شاخهٔ `Amitar` مستقیماً force-push نمی‌شود و merge باید تا سبزشدن CI کامل متوقف بماند.

## Android و خطای دانلود JAR

برای رفع timeout فایل‌های libmpv از این مسیر استفاده کنید:

```powershell
python tool\prepare_media_kit_android_jars.py
python tool\build.py android
```

`AMITAR_GOOGLE_MAVEN_MIRROR` برای Google Maven و `AMITAR_MEDIA_KIT_RELEASE_BASE_URL` برای mirror فایل‌های GitHub Release است؛ این دو متغیر جای یکدیگر را نمی‌گیرند. هر فایل mirror باید با checksum بالادستی تطابق داشته باشد. میرور Google Maven به‌تنهایی فایل‌های JAR منتشرشده در GitHub را میزبانی نمی‌کند.

## نسخه و خروجی‌ها

نسخهٔ برنامه دقیقاً `1.0.0` و مقدار Pub دقیقاً `1.0.0+1` باقی می‌ماند. نسخه را افزایش ندهید. خروجی‌های APK/AAB/Web/Desktop فقط بعد از اجرای واقعی build و بررسی artifactها قابل اعلام هستند؛ این بسته سورس به‌تنهایی حاوی باینری کامپایل‌شده نیست.
