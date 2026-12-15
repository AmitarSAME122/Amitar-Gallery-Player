# راهنمای Mirror بسته‌ها بر اساس اکوسیستم

## Mirror عمومی واحد برای همهٔ زبان‌ها وجود ندارد

مدیرهای بسته از پروتکل، ساختار metadata و روش احراز هویت متفاوتی استفاده می‌کنند. نمی‌توان یک میزبان عمومی را فرض کرد که Flutter/Pub، npm، PyPI، Maven/Gradle، Go Modules، Cargo، NuGet و بسته‌های سیستم‌عامل را با یک URL یکسان و قابل‌جایگزینی سرویس بدهد.

برای Mirror/Cache چنداکوسیستمی، یک Repository Manager راه‌اندازی کنید و برای هر نوع upstream یک **Remote Repository جداگانه** بسازید؛ سپس Remoteها و مخزن‌های داخلی را با **Virtual Repository همان نوع بسته** تجمیع کنید. مستندات JFrog Artifactory از Pub/Dart، npm، PyPI، Maven، Gradle، Go Modules، Cargo، NuGet و قالب‌های دیگر پشتیبانی را فهرست می‌کند. Virtual Repository برای هر نوع بسته یک نقطهٔ دسترسی مشترک می‌سازد، نه یک URL مشترک برای همهٔ Package Managerها.

- [انواع بسته‌های پشتیبانی‌شده در JFrog](https://docs.jfrog.com/artifactory/docs/supported-package-types)
- [مخازن Pub/Dart در JFrog](https://docs.jfrog.com/artifactory/docs/pub-repositories)
- [Virtual Repository در JFrog](https://docs.jfrog.com/artifactory/docs/virtual-repositories)
- [پشتیبانی Pub/Flutter در Nexus](https://help.sonatype.com/en/pub-repositories.html)

## Flutter و Dart — گزینهٔ اصلی TUNA

مستندات Flutter در حال حاضر TUNA را به‌عنوان Mirror جامعه‌محور برای فایل‌های SDK/artifact و Pub فهرست می‌کنند. در PowerShell ویندوز، این مقادیر را فقط برای **همان ترمینال جاری** قرار بده:

```powershell
$env:PUB_HOSTED_URL = 'https://mirrors.tuna.tsinghua.edu.cn/dart-pub'
$env:FLUTTER_STORAGE_BASE_URL = 'https://mirrors.tuna.tsinghua.edu.cn/flutter'
```

**مقدار پیشنهادی `FLUTTER_STORAGE_BASE_URL` برای این گزینه دقیقاً این است:**

```text
https://mirrors.tuna.tsinghua.edu.cn/flutter
```

این متغیر برای دریافت SDK و artifactهای Flutter/engine است. `PUB_HOSTED_URL` رجیستری بسته‌های Dart است. این دو آدرس وظیفهٔ متفاوت دارند و هنگام دریافت هم‌زمان Artifact و پکیج ممکن است هر دو لازم شوند.

### گزینهٔ جایگزین CFUG

```powershell
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
```

معادل در CMD برای نشست جاری:

```bat
set "PUB_HOSTED_URL=https://mirrors.tuna.tsinghua.edu.cn/dart-pub"
set "FLUTTER_STORAGE_BASE_URL=https://mirrors.tuna.tsinghua.edu.cn/flutter"
```

برای بازگشت به مقدارهای پیش‌فرض Flutter/Pub در همان نشست PowerShell:

```powershell
Remove-Item Env:PUB_HOSTED_URL -ErrorAction SilentlyContinue
Remove-Item Env:FLUTTER_STORAGE_BASE_URL -ErrorAction SilentlyContinue
```

این مقادیر داخل سورس پروژه قرار نگرفته‌اند و مخزن محیط سراسری توسعه‌دهنده را تغییر نمی‌دهد. Flutter هشدار می‌دهد Mirrorهای جامعه‌محور مستقل اداره می‌شوند و تیم Flutter دسترس‌پذیری بلندمدت آن‌ها را تضمین نمی‌کند. [مستند رسمی Flutter درباره Mirrorها](https://docs.flutter.dev/community/china)

## نمونهٔ Mirror برای سایر اکوسیستم‌ها

نمونه‌های زیر endpoint مخصوص هر اکوسیستم‌اند. پیش از استفاده، وضعیت فعلی، گواهی TLS و دسترسی از شبکهٔ خود را بررسی کنید.

| اکوسیستم | نمونهٔ نشانی/تنظیم | محدوده |
|---|---|---|
| Python / PyPI | `https://mirrors.tuna.tsinghua.edu.cn/pypi/web/simple` | فهرست پکیج Python؛ تنظیم جداگانه در pip/uv |
| Go Modules | `GOPROXY=https://goproxy.cn,direct` | پروکسی ماژول‌های Go؛ کنترل checksum همچنان سازوکار جداگانهٔ Go را دارد |
| Rust / Cargo | `sparse+https://rsproxy.cn/index/` | ایندکس sparse در Cargo؛ دریافت crate با پیکربندی متناسب همین سرویس |
| Rust toolchain | `RUSTUP_DIST_SERVER=https://rsproxy.cn` و `RUSTUP_UPDATE_ROOT=https://rsproxy.cn/rustup` | توزیع و metadata ابزار rustup؛ این تنظیم جایگزین ایندکس Cargo نیست |
| Maven Central | `https://maven.aliyun.com/repository/public` | Artifactهای Maven Central در Maven/Gradle |
| Android Google Maven | `https://maven.aliyun.com/repository/google` | Artifactهای Google Android؛ در صورت امکان `google()` را به‌عنوان fallback نگه دارید |
| npm | `https://registry.npmjs.org` (رسمی) | رجیستری npm؛ برای Cache خصوصی از Remote Repository سازگار با npm استفاده کنید |
| NuGet | منبع رسمی NuGet.org یا Remote/Virtual سازگار با NuGet | بسته‌های .NET؛ Source mapping و اعتبارنامه را مستقل تنظیم کنید |

Mirror مربوط به Maven Central را جایگزین مخزن Google Android یا Gradle Plugin Portal نکنید. حل پلاگین‌ها، artifactهای Android و وابستگی‌های Maven Central محدوده‌های مخزن جدا هستند. در صورت امکان مخزن‌های استاندارد را به‌عنوان fallback معتبر نگه دارید.

## پیشنهاد انتخاب

- **توسعه‌دهندهٔ فردی:** در صورت دسترسی، از رجیستری رسمی استفاده کن. اگر دریافت‌های Flutter به‌دلیل محدودیت شبکه ناموفق‌اند، مقدارهای TUNA بالا را امتحان کن و در صورت اختلال، CFUG را جایگزین کن.
- **تیم توسعه:** Artifactory یا Nexus را با Remote/Virtual Repository جدا برای هر اکوسیستم پیکربندی کنید. احراز هویت، TLS، سیاست نگهداری cache و پایش upstream را هم فعال کنید. تنظیمات محیط محلی و CI باید از یک الگوی مشترک پیروی کنند.
- **مخزن عمومی GitHub:** متغیرهای Mirror، اعتبارنامهٔ رجیستری خصوصی، فایل `.npmrc` شخصی، Maven settings دارای token و مسیر مطلق SDK را commit نکنید. برای رجیستری احراز هویت‌شده از GitHub Actions Secrets استفاده کنید.

Mirror فقط مسیر دسترسی را بهتر می‌کند؛ DNS خراب، Proxy مسدود، زمان نادرست سیستم، TLS inspection، اعتبارنامهٔ اشتباه یا حذف وابستگی از upstream را به‌تنهایی اصلاح نمی‌کند. قفل وابستگی‌ها و بررسی صحت بسته‌ها را غیرفعال نکنید.
