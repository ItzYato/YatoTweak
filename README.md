# YatoTweak

A free app that makes Windows 11 lighter, quieter and faster for gaming and everyday use, in a few clicks and with nothing to install.

**[Download the latest version](https://github.com/ItzYato/YatoTweak/releases/latest)** · **[Documentation](https://github.com/ItzYato/YatoTweak/wiki)**

<p align="center"><img src="Assets/Screenshots/home-en.png" width="820" alt="YatoTweak home page"></p>

## What it does

- Removes pre-installed apps you do not need.
- Turns off telemetry, tracking, ads and suggestions in Windows.
- Turns off Copilot, Recall and other AI features if you want.
- Tidies up the taskbar, Start menu and File Explorer.
- Every change can be undone.

## What is new in YatoTweak

- **Full Arabic interface**, right to left. English is available in Settings.
- **Gaming Mode**: applies changes that suit gamers and keeps the Microsoft Store, the Xbox app, Gaming Services and everything games need.
- **Save my settings**: a home page button that saves a copy of your current settings before any change. If something goes wrong, open the app again and click **Restore a backup**. The app asks where to save the copy and under which name. If you saved it outside the suggested folder, pick its file in the restore window.
- **PC check**: checks your PC and tells you what holds it back in games, with advice for every point: display refresh rate (raised in one click), RAM speed and sticks (is XMP or EXPO off?), system drive space and type, graphics driver age, power settings, Game Mode, a pending restart, the number of startup apps, and heavy manufacturer software such as MSI Center or Armoury Crate that does not match your hardware. It changes nothing unless you press a fix button. Copy the report as text ready for Discord, or save it as an image (PNG or JPG) where and under which name you choose.
- **After-update check**: compares the settings you applied last time with your PC now, shows what a Windows update put back, and gets them ready to apply again in one click.
- **Connection check**: ping, jitter and packet loss to data centers in the UAE, Frankfurt, Paris and London, and to your own router, to tell whether spikes come from your home network or your provider. It shows your connection type and speed, runs a real download and upload test through Cloudflare (it can use about half a gigabyte), measures the ping under load and grades it, warns about power saving on your network card with a fix button, and compares your DNS with Cloudflare and Google with a switch button and a button to go back. DNS does not change your ping inside games, and the app says so.
- **Safe cleanup**: first shows the size of temporary files, old Windows Update files, crash dumps and the Delivery Optimization cache, then deletes what you pick after you confirm. Only files older than one day, and never the Recycle Bin, Windows.old or the shader cache.
- **Startup apps**: the programs that start with Windows, each with an on and off switch, the same way Task Manager does it.
- **A restore point before every apply**: Windows normally keeps only one every 24 hours; YatoTweak makes a new one each time you apply changes.
- **Update notice**: when it opens, the app asks GitHub for the latest version and shows a button on the home page if a newer one is out. Nothing about your PC is sent.
- **Extra tweaks**:
  - Stop Microsoft Edge from running in the background.
  - Turn off PowerShell 7 telemetry.
  - Turn off NVIDIA driver telemetry.
  - Turn on hardware-accelerated GPU scheduling (HAGS).
  - Turn off MPO, for flicker or stutter with more than one screen.
  - Turn off hibernation and free the space used by hiberfil.sys.
  - Turn on Windows Game Mode.
  - Turn on optimizations for windowed games (lower latency, and Auto HDR and variable refresh rate can work in DirectX 10 and 11 games).
  - Turn off Memory integrity in Core isolation, an option Microsoft mentions for better gaming performance, with a warning that it lowers protection.
  - The High performance power plan. It is not applied on dual-chip Ryzen X3D processors, which run better on Balanced.
  - The hidden Ultimate Performance power plan, with the same exception. An existing copy is reused, and undo deletes only the copy the app made.
  - Stop Store apps from running in the background.
  - Turn off Windows Dynamic Lighting so it does not fight your RGB software.
  - Turn off power saving on the wired network card (Energy-Efficient Ethernet and similar), a known cause of short dropouts on some cards.
  - Steadier ping on Wi-Fi: less background scanning, prefer the 5 GHz band, and turn off Wi-Fi power saving.

Gaming Mode turns on Game Mode, the windowed games optimizations and the wired network card fix by itself. The rest is optional in Custom Mode. Every change is explained in the [Features](https://github.com/ItzYato/YatoTweak/wiki/Features) page.

## How to use

1. Download `YatoTweak.zip` from the [latest release](https://github.com/ItzYato/YatoTweak/releases/latest) and extract it to any folder.
2. Double-click `YatoTweak.exe` (or `Run.bat`). The source of `YatoTweak.exe` is in `Launcher\YatoTweak.cs`.
3. If SmartScreen appears, click **More info**, then **Run anyway**. It appears because the file is not code-signed, which is normal for free tools.
4. Accept the administrator prompt.
5. On the home page, click **Save my settings** first, then pick **Gaming Mode**, **Default Mode** or **Custom Mode**.

The app opens without a command window. While changes are applied, every step is listed inside the app, and anything that failed shows in red. The full details are in the log (menu, then **Logs**). The app stays open after applying.

Suggested folder for your saved copies: `%LOCALAPPDATA%\YatoTweak\Backups`

<p align="center"><img src="Assets/Screenshots/apply-ar.png" width="480" alt="The apply window"></p>

## Report a bug

[Open an issue](https://github.com/ItzYato/YatoTweak/issues), or pick **Report a bug** in the app menu. Attach the log if you can (menu, then **Logs**).

## Warning

Gaming Mode and Default Mode create a new system restore point before every apply, but you use the app at your own risk. See [Reverting Changes](https://github.com/ItzYato/YatoTweak/wiki/Reverting-Changes).

## License

MIT License. The original project is by Raphire; the changes are by Yato. See `LICENSE` and `NOTICE`.

---

<div dir="rtl">

## بالعربية

برنامج مجاني يخفّف ويندوز 11 ويجعله أهدأ وأسرع للألعاب والاستخدام اليومي، بضغطات قليلة وبلا تثبيت.

**[تحميل آخر إصدار](https://github.com/ItzYato/YatoTweak/releases/latest)** · **[الشرح](https://github.com/ItzYato/YatoTweak/wiki)**

<p align="center"><img src="Assets/Screenshots/home-ar.png" width="820" alt="الصفحة الرئيسية في YatoTweak"></p>

## ماذا يفعل

- يحذف التطبيقات المثبتة مسبقاً التي لا تحتاجها.
- يوقف التتبع وجمع البيانات والإعلانات والاقتراحات في ويندوز.
- يوقف Copilot و Recall وميزات الذكاء الاصطناعي إذا أردت.
- يرتّب شريط المهام وقائمة ابدأ ومستكشف الملفات.
- يمكن التراجع عن كل تعديل.

## الجديد في YatoTweak

- **واجهة عربية كاملة** من اليمين إلى اليسار، والإنجليزية متاحة من الإعدادات.
- **وضع الألعاب**: يطبّق تعديلات مناسبة للاعبين ويُبقي متجر مايكروسوفت وتطبيق Xbox و Gaming Services وكل ما تحتاجه الألعاب.
- **حفظ إعداداتي**: زر في الصفحة الرئيسية يحفظ نسخة من إعداداتك الحالية قبل أي تعديل. إذا حصلت مشكلة، افتح البرنامج مرة أخرى وستجد النسخة ظاهرة، واضغط «استرجاع نسخة» لإرجاعها. يسألك البرنامج أين تحفظ النسخة وبأي اسم، وإذا حفظتها خارج المجلد المقترح تختار ملفها من نافذة الاسترجاع.
- **فحص الجهاز**: يفحص جهازك ويخبرك بما ينقصه للألعاب مع نصيحة لكل نقطة: تردد الشاشة (ويرفعه بضغطة)، وسرعة الرام وعدد شرائحها (هل XMP أو EXPO مطفأة)، ومساحة قرص النظام ونوعه، وعمر تعريف كرت الشاشة، وإعدادات الطاقة، ووضع اللعبة، وإعادة التشغيل المعلّقة، وعدد برامج بدء التشغيل، وبرامج الشركات المصنّعة الثقيلة مثل MSI Center و Armoury Crate التي لا تطابق عتاد جهازك. لا يغيّر شيئاً إلا إذا ضغطت زر الإصلاح. بعد الفحص تنسخ التقرير نصاً جاهزاً لديسكورد، أو تحفظه صورة (PNG أو JPG) في المكان وبالاسم الذي تختاره.
- **فحص بعد التحديث**: يقارن الإعدادات التي طبّقتها آخر مرة بحالة جهازك الآن، ويخبرك بما أرجعه تحديث ويندوز، ثم يجهّزها لك لتطبقها من جديد بضغطة.
- **فحص الاتصال**: يقيس البنق والتذبذب وفقدان الحزم إلى مراكز بيانات في الإمارات وفرانكفورت وباريس ولندن، وإلى الراوتر نفسه ليعرف هل القفزات من شبكة بيتك أو من مزوّد الإنترنت، ويبين نوع اتصالك وسرعته، ويقيس سرعة التحميل والرفع الفعلية عبر خوادم Cloudflare (قد يستهلك نحو نصف غيغابايت من البيانات) ويقيس البنق أثناء التحميل والرفع ويعطيه تقييماً، وينبهك إلى خصائص توفير الطاقة في كرت الشبكة مع زر لإصلاحها، ويقارن سرعة الـ DNS الحالي بـ Cloudflare و Google مع زر للتبديل وزر لإرجاع السابق. الـ DNS لا يغيّر البنق داخل اللعبة، والبرنامج يقول ذلك بوضوح.
- **تنظيف آمن**: يحسب أولاً حجم الملفات المؤقتة وملفات تحديث ويندوز القديمة وملفات الأعطال وذاكرة تحسين التوصيل، ثم يحذف ما تختاره بعد تأكيدك. يحذف فقط الملفات الأقدم من يوم، ولا يلمس سلة المحذوفات ولا Windows.old ولا ذاكرة الشيدر.
- **برامج بدء التشغيل**: قائمة بالبرامج التي تعمل مع ويندوز، توقف أي واحد منها أو تعيده بمفتاح تشغيل وإيقاف، بالطريقة نفسها التي يستخدمها مدير المهام.
- **نقطة استعادة قبل كل تطبيق**: ويندوز يكتفي عادةً بنقطة واحدة كل 24 ساعة، أما YatoTweak فيُنشئ نقطة جديدة في كل مرة تطبّق فيها تغييرات.
- **التنبيه بالتحديثات**: عند فتح البرنامج يسأل GitHub عن آخر إصدار، ويظهر زر في الصفحة الرئيسية إذا توفرت نسخة أحدث. لا يُرسل أي معلومات عن جهازك.
- **تعديلات إضافية**:
  - منع مايكروسوفت إيدج من العمل في الخلفية.
  - إيقاف تتبع PowerShell 7.
  - إيقاف تتبع تعريف إنفيديا.
  - تشغيل جدولة كرت الشاشة المسرَّعة بالعتاد (HAGS).
  - إيقاف MPO، لمن عنده وميض أو تقطيع مع أكثر من شاشة.
  - إيقاف الإسبات وتوفير مساحة ملف hiberfil.sys.
  - تشغيل وضع اللعبة في ويندوز.
  - تشغيل تحسينات الألعاب في وضع النافذة (تأخير أقل، ويتيح Auto HDR ومعدل التحديث المتغير في ألعاب DirectX 10 و 11).
  - إيقاف «تكامل الذاكرة» في عزل النواة، وهو خيار تذكره مايكروسوفت لتحسين أداء الألعاب، مع تنبيه بأنه يقلل الحماية.
  - خطة الطاقة «أداء عالٍ»، ولا تُطبَّق على معالجات Ryzen X3D ذات الشريحتين لأن الخطة المتوازنة أفضل لها.
  - خطة الطاقة «الأداء الفائق» المخفية في ويندوز، بنفس الاستثناء. تُستخدم الخطة الموجودة إن وُجدت، والتراجع يحذف النسخة التي أنشأها البرنامج فقط.
  - منع تطبيقات المتجر من العمل في الخلفية.
  - إيقاف الإضاءة الديناميكية في ويندوز حتى لا تتعارض مع برامج الإضاءة.
  - إيقاف توفير الطاقة في كرت الشبكة السلكي (Energy-Efficient Ethernet وما يشبهه)، وهو سبب معروف للانقطاعات القصيرة في بعض الكروت.
  - بنق أثبت على الواي فاي: بحث أقل في الخلفية، وتفضيل شبكة 5 غيغاهرتز، وإيقاف توفير طاقة الواي فاي.

وضع الألعاب يشغّل منها تلقائياً: وضع اللعبة وتحسينات الألعاب في وضع النافذة وإيقاف توفير الطاقة في كرت الشبكة السلكي. الباقي اختياري من «الوضع المخصص». وكل تعديل مشروح في صفحة [التغييرات](https://github.com/ItzYato/YatoTweak/wiki/Features).

## طريقة التشغيل

1. نزّل ملف `YatoTweak.zip` من [صفحة الإصدارات](https://github.com/ItzYato/YatoTweak/releases/latest) وفك الضغط عنه في أي مجلد.
2. اضغط مرتين على `YatoTweak.exe` (أو `Run.bat` إن أردت). مصدر `YatoTweak.exe` موجود في `Launcher\YatoTweak.cs`.
3. إذا ظهرت رسالة «حماية ويندوز» فاضغط «مزيد من المعلومات» ثم «تشغيل على أي حال». تظهر لأن الملف غير موقَّع رقمياً، وهذا معتاد في البرامج المجانية.
4. وافق على نافذة صلاحيات المسؤول.
5. في الصفحة الرئيسية اضغط «حفظ إعداداتي» أولاً، ثم اختر «وضع الألعاب» أو «الوضع الموصى به» أو «الوضع المخصص».

البرنامج يفتح بدون نافذة أوامر، ولا تظهر هذه النافذة أثناء التطبيق. عند تطبيق التغييرات تظهر كل خطوة داخل البرنامج نفسه، وما فشل منها يظهر باللون الأحمر. التفاصيل الكاملة في ملف السجلات، من القائمة ثم «السجلات».

عند حفظ نسخة من إعداداتك يسألك البرنامج أين تحفظها وبأي اسم. المجلد المقترح:

`%LOCALAPPDATA%\YatoTweak\Backups`

<p align="center"><img src="Assets/Screenshots/apply-ar.png" width="480" alt="نافذة تطبيق التغييرات"></p>

## الإبلاغ عن مشكلة

افتح [صفحة المشاكل](https://github.com/ItzYato/YatoTweak/issues)، أو من قائمة البرنامج اختر «الإبلاغ عن مشكلة». أرفق ملف السجلات إن أمكن، تجده من القائمة ثم «السجلات».

## تنبيه

وضع الألعاب والوضع الموصى به يُنشئان نقطة استعادة جديدة للنظام قبل كل تطبيق، لكن استخدام البرنامج على مسؤوليتك. راجع صفحة [التراجع عن التغييرات](https://github.com/ItzYato/YatoTweak/wiki/Reverting-Changes).

## الترخيص

رخصة MIT. حقوق المشروع الأصلي لـ Raphire، والتعديلات لـ Yato. التفاصيل في ملفي `LICENSE` و `NOTICE`.

</div>
