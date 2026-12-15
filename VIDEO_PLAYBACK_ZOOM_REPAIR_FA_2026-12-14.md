# گزارش اصلاح کنترل‌های محوشونده و پخش ویدیو در موبایل — AmitarGalleryPlayer

**تاریخ:** ۱۴ دسامبر ۲۰۲۶  
**نسخهٔ برنامه:** `1.0.0+1`  
**مبنای اصلاح:** بستهٔ ممیزی انتشار 1.0.0+1

## ۱. کنترل‌های محوشونده و تعامل

- `_AutoHidePlayerChrome` والد مشترک viewport رسانه و کنترل‌هاست؛ Listener تمام‌صفحهٔ sibling روی تصویر نیست. `Listener(behavior: HitTestBehavior.opaque)` در مسیر ancestor رویداد تعامل را مشاهده می‌کند، درحالی‌که همان Pointer به رسانه و کنترل واقعی می‌رسد.
- کنترل‌ها علاوه بر `AnimatedOpacity` با `IgnorePointer` محافظت می‌شوند؛ کنترل صفر-شفاف قابل کلیک باقی نمی‌ماند. اولین لمس روی لایهٔ کاملاً مخفی، کنترل‌ها را آشکار می‌کند؛ لمس بعدی دکمه را فعال می‌کند.
- شناسه‌های Pointer فعال تا پایان drag، pinch یا trackpad pan/zoom نگهداری می‌شوند؛ تایمر fade تا پایان همهٔ Pointerها آغاز نمی‌شود. کنترل ویدیو در حالت pause باقی می‌ماند.
- مهلت محوشدن بعد از آخرین تعامل در پلیر اصلی ۵ ثانیه است؛ نوار ناوبری فشرده نیز با مهلت متناسب ۴/۵ ثانیه رفتار می‌کند.

## ۲. اولویت منابع هنگام پخش موبایل

- صف thumbnail روی Android/iOS/Web حداکثر یک کار کم‌اولویت هم‌زمان و روی دسکتاپ دو کار مجاز می‌کند.
- شروع استخراج thumbnail، فریم ویدیو یا artwork جدید هنگام foreground بودن Player، بازشدن/پخش ویدیو یا background بودن برنامه متوقف می‌شود.
- پیمایش PhotoManager پیش از هر asset و پیمایش پوشه پیش از هر فایل به دروازهٔ اولویت مراجعه می‌کند؛ بنابراین بعد از شروع پخش، کار پس‌زمینه در اولین مرز asset/file مکث می‌کند.
- استخراجی که پیش از فعال‌شدن اولویت شروع شده به‌زور لغو نمی‌شود؛ API فعلی `stream_thumbnail` مسیر cancellation برای آن فراهم نمی‌کند و همان یک کار می‌تواند تا پایان کوتاه‌مدت منابع را مصرف کند.

## ۳. مسیر رندر ویدیو روی موبایل

- شتاب سخت‌افزاری فعال باقی می‌ماند و Android از `hwdec=auto-safe` استفاده می‌کند. این تنظیم با مسیر پیش‌فرض مستندشدهٔ MPV/media_kit همسو است؛ تحمیل `mediacodec` روی همهٔ چیپ‌ست‌ها توصیه نمی‌شود.
- مقیاس خروجی ویدیو در Android برابر `0.86` و در iOS برابر `0.92` است؛ این کاهش، اندازهٔ خروجی رندر/texture را کم می‌کند، نه اینکه hardware decoding را خاموش کند. ممکن است اندکی از وضوح نهایی بکاهد.
- وقتی mobile scale فعال است، `setSize(width,height)` روی Android/iOS فراخوانی نمی‌شود؛ در سایر native desktopها اندازهٔ خروجی بر اساس viewport و DPR، با سقف ۲۵۶۰ پیکسل و debounce ۳۲۰ میلی‌ثانیه تنظیم می‌شود. Web مسیر مدیریت‌شدهٔ مرورگر را حفظ می‌کند.
- لایهٔ اصلی Player بدون blur است؛ `_MediaControlSurface` نیز روی Android/iOS و viewport فشرده از `BackdropFilter` عبور می‌کند. سطح Video در حالت ۱× و بدون pan مستقیم رندر می‌شود؛ لایهٔ Transform فقط هنگام زوم/جابه‌جایی فعال می‌شود.

## ۴. محدودیت و روش اعتبارسنجی

- hardware decode امن ممکن است برای codec/profile ناسازگار به software fallback کند. عملکرد نهایی به codec، رزولوشن، نرخ فریم، bitrate، حافظه، GPU/driver، گرمای دستگاه و سرعت منبع وابسته است. مقیاس رندر، تداخل thumbnail و blur را کم می‌کند اما نمی‌تواند decoder نرم‌افزاریِ یک codec سنگین را روی همهٔ گوشی‌ها به hardware تبدیل کند.
- بنچمارک واقعی باید با build انتشار یا Profile روی دستگاه Android/iOS انجام شود؛ Debug mode برای قضاوت دربارهٔ frame pacing معیار مناسبی نیست.
- این محیط Flutter/Dart و دستگاه موبایل متصل ندارد؛ بنابراین `flutter analyze`، `flutter test`، native build و آزمون frame pacing فیزیکی در این نوبت اجرا نشده‌اند. نتایج آزمون‌های Python قرارداد سورس هستند، نه اثبات عملکرد دستگاه.

## ۵. دستورهای کنترل روی میزبان Flutter

```powershell
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test --reporter expanded
flutter run --release -d <android-device-id>
```

برای بررسی لگ، روی همان فایل ویدیو نرخ فریم و bitrate را ثبت کنید، سپس Debug و Release را جداگانه مقایسه کنید. اگر فقط codec/profile خاصی کند است، fallback نرم‌افزاری decoder محتمل‌تر از مشکل UI است.
