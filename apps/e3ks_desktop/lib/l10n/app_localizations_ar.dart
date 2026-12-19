// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class LAr extends L {
  LAr([String locale = 'ar']) : super(locale);

  @override
  String get appName => 'E3KS';

  @override
  String get tagline => 'تبديل ألوان المستندات وخطوطها';

  @override
  String get languageName => 'العربية';

  @override
  String get dropHere => 'أفلِت ملف Word أو PowerPoint أو PDF هنا';

  @override
  String get orDivider => 'ــ أو ــ';

  @override
  String get chooseFile => 'اختر ملف…';

  @override
  String get supported =>
      'الصيغ المدعومة: ‎.docx‎ و‎.pptx‎ و‎.pdf‎ (ألوان فقط)';

  @override
  String get reading => 'جارٍ قراءة المستند…';

  @override
  String get tabColors => 'الألوان';

  @override
  String get tabFonts => 'الخطوط';

  @override
  String get tabIdentities => 'الهويات المحفوظة';

  @override
  String get tabIdentitiesShort => 'الهويات';

  @override
  String get tabPreview => 'المعاينة';

  @override
  String get identityColors => 'ألوان المحتوى';

  @override
  String get identityColorsHint => 'ألوان تظهر في محتوى المستند.';

  @override
  String get inheritedColors => 'ألوان موروثة';

  @override
  String get inheritedColorsHint => 'ألوان من قوالب Word لا تظهر في المحتوى.';

  @override
  String get pickReplacement => 'اختر اللون البديل';

  @override
  String colorUsage(int count, Object role, Object parts) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موضع',
      many: '$count موضع',
      few: '$count مواضع',
      two: 'موضعان',
      one: 'موضع واحد',
    );
    return '$_temp0 · $role · $parts';
  }

  @override
  String occurrences(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موضع',
      many: '$count موضع',
      few: '$count مواضع',
      two: 'موضعان',
      one: 'موضع واحد',
      zero: 'بلا مواضع',
    );
    return '$_temp0';
  }

  @override
  String get emptyColors => 'افتح مستندًا لعرض ألوانه.';

  @override
  String get emptyFonts => 'افتح مستندًا لعرض خطوطه.';

  @override
  String get replacementColor => 'اللون البديل';

  @override
  String get removeMapping => 'أزل التبديل';

  @override
  String get confirm => 'اعتمد';

  @override
  String contrastReadable(Object ratio) {
    return 'التباين مع الأبيض $ratio:1 ✓ مقروء';
  }

  @override
  String contrastLow(Object ratio) {
    return 'التباين مع الأبيض $ratio:1 — منخفض';
  }

  @override
  String get fontsHint =>
      'الخطّ اللاتيني والعربي منفصلان في OOXML، ويُضبط كل واحد وحده.';

  @override
  String get latinFont => 'الخط الإنجليزي';

  @override
  String get arabicFont => 'الخط العربي';

  @override
  String get keepAsIs => 'اتركه كما هو';

  @override
  String get protectedFonts => 'خطوط محميّة';

  @override
  String get protectedFontsHint =>
      'خطوط أحادية العرض. مستثناة من التبديل لأن استبدالها يغيّر المحاذاة.';

  @override
  String get likelyCodeFont => 'الأرجح أنه خط كود';

  @override
  String get before => 'قبل';

  @override
  String get after => 'بعد';

  @override
  String get showNumbers => 'أظهِر ترقيم الفقرات';

  @override
  String get jumpToSection => 'انتقل إلى قسم';

  @override
  String get nextChange => 'التغيير التالي';

  @override
  String get previousChange => 'التغيير السابق';

  @override
  String get noChangesYet => 'لا تغييرات';

  @override
  String get fitWidth => 'ملء العرض';

  @override
  String get actualSize => 'مقاس حقيقي';

  @override
  String get zoomIn => 'تكبير';

  @override
  String get zoomOut => 'تصغير';

  @override
  String pageOf(int n, int total) {
    return 'صفحة $n من $total';
  }

  @override
  String get inspectingDocument => 'جارٍ فحص المستند';

  @override
  String get previewLoadingRest => 'بقيّة الصفحات قيد الاستخراج';

  @override
  String get sectionBody => 'المتن';

  @override
  String get sectionHeader => 'الترويسة';

  @override
  String get sectionFooter => 'التذييل';

  @override
  String get sectionFootnotes => 'الحواشي';

  @override
  String get sectionEndnotes => 'التعليقات الختامية';

  @override
  String get sectionComments => 'التعليقات';

  @override
  String get partStyles => 'الأنماط';

  @override
  String get partTheme => 'الثيم';

  @override
  String get partNumbering => 'القوائم';

  @override
  String get partNotes => 'الملاحظات';

  @override
  String get partSlideLayouts => 'تخطيطات الشرائح';

  @override
  String get partSlideMasters => 'الشرائح الرئيسة';

  @override
  String get partPresentation => 'العرض';

  @override
  String get roleText => 'لون نص';

  @override
  String get roleParagraphFill => 'خلفية فقرة';

  @override
  String get roleCellFill => 'خلفية خلية';

  @override
  String get roleRowFill => 'خلفية صف';

  @override
  String get roleTableFill => 'خلفية جدول';

  @override
  String get roleRunFill => 'خلفية نص';

  @override
  String get roleShadingPattern => 'نمط تظليل';

  @override
  String get roleBorder => 'حد';

  @override
  String get rolePageBackground => 'خلفية صفحة';

  @override
  String get roleGraphics => 'رسوميات';

  @override
  String get roleThemePalette => 'لوحة الثيم';

  @override
  String get roleOther => 'غير محدّد';

  @override
  String get familyRed => 'أحمر';

  @override
  String get familyOrange => 'برتقالي';

  @override
  String get familyGold => 'أصفر/ذهبي';

  @override
  String get familyGreen => 'أخضر';

  @override
  String get familyTeal => 'أزرق مخضرّ';

  @override
  String get familyCyan => 'سماوي';

  @override
  String get familyBlue => 'أزرق';

  @override
  String get familyPurple => 'بنفسجي';

  @override
  String get familyPink => 'وردي';

  @override
  String get familyNeutral => 'رمادي/محايد';

  @override
  String get toneVeryDark => 'داكن جدًا';

  @override
  String get toneDark => 'داكن';

  @override
  String get toneMedium => 'متوسط';

  @override
  String get toneLight => 'فاتح';

  @override
  String get toneVeryLight => 'فاتح جدًا';

  @override
  String get slotAscii => 'لاتيني';

  @override
  String get slotHighAnsi => 'لاتيني موسّع';

  @override
  String get slotComplexScript => 'عربي/معقّد';

  @override
  String get slotEastAsian => 'شرق آسيوي';

  @override
  String get slotDrawing => 'رسوميات';

  @override
  String get identitiesHint => 'مجموعة ألوان وخطوط محفوظة، تصلح لأي مستند.';

  @override
  String get saveIdentity => 'احفظ كهويّة';

  @override
  String get saveIdentityDisabled => 'لا تغييرات لحفظها';

  @override
  String get identityName => 'اسم الهوية';

  @override
  String get identityNameHint => 'مثال: أكاديمية طويق';

  @override
  String get applyIdentity => 'طبّق';

  @override
  String get deleteIdentity => 'احذف';

  @override
  String get noIdentities => 'لا هويات محفوظة.';

  @override
  String get documentFacts => 'نتائج الفحص';

  @override
  String get factDesignColors => 'ألوان التصميم';

  @override
  String get factInheritedColors => 'ألوان موروثة';

  @override
  String get factFonts => 'خطوط';

  @override
  String get factScannedParts => 'أجزاء مفحوصة';

  @override
  String get export => 'تصدير';

  @override
  String get exporting => 'جارٍ التصدير…';

  @override
  String get exported => 'تم الحفظ';

  @override
  String get exportBlocked => 'أُلغيت الكتابة — لم يُنشأ أي ملف';

  @override
  String get exportBlockedWhy =>
      'فشل التحقّق من الملف الناتج، فأُلغيت الكتابة.';

  @override
  String get reportColorsReplaced => 'ألوان تغيّرت';

  @override
  String get reportFontsReplaced => 'خطوط تغيّرت';

  @override
  String get reportPartsChanged => 'أجزاء تغيّرت';

  @override
  String get reportFontsProtected => 'خطوط حُميت';

  @override
  String reportUnmatched(Object colors) {
    return 'ألوان غير موجودة في المستند: $colors';
  }

  @override
  String get close => 'إغلاق';

  @override
  String get cancel => 'إلغاء';

  @override
  String get save => 'حفظ';

  @override
  String get reset => 'تراجع عن الكل';

  @override
  String changesBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تغيير',
      many: '$count تغيير',
      few: '$count تغييرات',
      two: 'تغييران',
      one: 'تغيير واحد',
      zero: 'بلا تغييرات',
    );
    return '$_temp0';
  }

  @override
  String get language => 'اللغة';

  @override
  String get aboutSection => 'عن التطبيق';

  @override
  String get aboutCopyright => '© 2026 m7md-d';

  @override
  String get aboutLicense =>
      'برنامج حرّ تحت رخصة جنو العمومية العامة، الإصدار الثالث. يُنشر بلا أي ضمان.';

  @override
  String get componentLicenses => 'رخص المكوّنات';

  @override
  String get roleShapeFill => 'تعبئة شكل';

  @override
  String get sectionSlides => 'الشرائح';

  @override
  String get errUnsupportedFormat =>
      'هذه الصيغة غير مدعومة. المدعوم اليوم: Word ‏(.docx) و PowerPoint ‏(.pptx) و PDF ‏(.pdf).';

  @override
  String get errForeignPartTouched =>
      'خلل داخلي: حاولت الصيغة الكتابة في جزء لا تملكه، فأُوقف التصدير.';

  @override
  String get errEncryptedPdf =>
      'ملف PDF هذا مشفّر أو محمي بكلمة مرور — لا يُعدَّل حفاظًا على سلامته.';

  @override
  String get errSignedPdf =>
      'ملف PDF هذا موقَّع رقميًا — أي تعديل يُبطل التوقيع، فأُوقفت العملية.';

  @override
  String get errMalformedPdf =>
      'ملف PDF تالف أو بنيته غير مدعومة، فتعذّرت قراءته بأمان.';

  @override
  String get pdfFontsUnsupported =>
      'دعم PDF يبدّل الألوان المتجهية والنصوص فقط — الخطوط المضمّنة والصور لا تُعدَّل.';

  @override
  String get partPdfPages => 'صفحة PDF';

  @override
  String get partPdfXObject => 'عنصر رسومي';

  @override
  String get licensesTitle => 'رخص المكوّنات';

  @override
  String get licensesHint => 'المكتبات مفتوحة المصدر المستعملة في التطبيق';

  @override
  String get licensesLoading => 'جارٍ التحميل…';

  @override
  String get licensesEmpty => 'لا رخص هنا';

  @override
  String licenseEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رخص',
      two: 'رخصتان',
      one: 'رخصة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get back => 'رجوع';

  @override
  String get focusedColor => 'متابعة اللون';

  @override
  String get clearFocus => 'أوقف المتابعة';

  @override
  String get noMatches => 'لا مواضع';

  @override
  String get tapColorHint => 'متابعة اللون في الصفحة';

  @override
  String get nextMatch => 'الموضع التالي';

  @override
  String get previousMatch => 'الموضع السابق';

  @override
  String get extractIdentity => 'استخرج الهوية من ملف مفتوح';

  @override
  String get extractIdentityHint => 'ألوان الملف مرتّبة بحسب الاستعمال';

  @override
  String get noOtherFiles => 'لا ملفات أخرى مفتوحة';

  @override
  String get labelPrimary => 'الأساسي';

  @override
  String get labelText => 'لون النصّ';

  @override
  String get labelBackground => 'الخلفية';

  @override
  String get labelAccent => 'مُكمّل';

  @override
  String get goToPage => 'اذهب إلى صفحة';

  @override
  String get showChangeMarks => 'أظهِر علامات التغيير';

  @override
  String get pickColorToTrack => 'التقاط لون من الصفحة';

  @override
  String get shadesOf => 'درجات هذا اللون';

  @override
  String get shadesHint => 'محسوبة من اللون المختار';

  @override
  String get settings => 'الإعدادات';

  @override
  String get fontsSection => 'خطوط المستندات';

  @override
  String get fontsSectionHint =>
      'المعاينة تستعمل خطوط المستند. ما ليس على الجهاز يُجلب ويُحفَظ هنا.';

  @override
  String get fetchFonts => 'اجلب الخطوط الناقصة';

  @override
  String get fetchFontsHint =>
      'يُرسَل اسم الخطّ فقط؛ لا يُرسَل المستند ولا اسمه.';

  @override
  String get fontFolder => 'مجلد خطوط';

  @override
  String get fontFolderHint => 'مصدر إضافي لخطوط المعاينة.';

  @override
  String get fontFolderClear => 'أزل المجلد';

  @override
  String get cachedFonts => 'خطوط محفوظة';

  @override
  String get cacheSize => 'المساحة المستهلكة';

  @override
  String get deleteAllFonts => 'احذف الكل';

  @override
  String get addFont => 'إضافة خط';

  @override
  String fontAdded(String family) {
    return 'أُضيف $family';
  }

  @override
  String get fontAddFailed => 'تعذّرت قراءة الملفّ كخطّ';

  @override
  String get hideNotice => 'إخفاء';

  @override
  String get deleteFont => 'احذف';

  @override
  String get noCachedFonts => 'لا خطوط محفوظة.';

  @override
  String get fontDeletedNote => 'المحذوف يبقى معروضًا حتى إعادة تشغيل التطبيق.';

  @override
  String fontsMissingOne(Object family) {
    return '«$family» غير متاح. تم استعمال خط التطبيق.';
  }

  @override
  String fontsMissingMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count خط غير متاح',
      many: '$count خط غير متاح',
      few: '$count خطوط غير متاحة',
      two: 'خطان غير متاحين',
    );
    return '$_temp0. تم استعمال خط التطبيق.';
  }

  @override
  String get fontsFetching => 'جارٍ جلب الخطوط…';

  @override
  String get showDetails => 'التفاصيل';

  @override
  String get retryFonts => 'أعد المحاولة';

  @override
  String get originEmbedded => 'مضمَّن في المستند';

  @override
  String get originBundled => 'مشحون مع التطبيق';

  @override
  String get originSystem => 'على الجهاز';

  @override
  String get originFolder => 'من مجلد الخطوط';

  @override
  String get originCached => 'محفوظ على القرص';

  @override
  String get originFetched => 'جُلب';

  @override
  String get originUnavailable => 'غير موجود على Google Fonts';

  @override
  String get originSubstituted => 'بديل مطابق في المقاسات';

  @override
  String get originOffline => 'تعذّر الاتصال';

  @override
  String get originDisabled => 'الجلب موقوف من الإعدادات';

  @override
  String get errNotAnArchive => 'تعذّر فتح الملف: ليس أرشيف OOXML.';

  @override
  String get errMissingContentTypes =>
      'الملف ينقصه جزء أساسي — ليس مستند Office.';

  @override
  String get errChecksumMismatch => 'الملف تالف أو غير مكتمل.';

  @override
  String errMalformedXml(Object part) {
    return 'جزء داخل المستند تالف: $part';
  }

  @override
  String errEmptyTextNode(int count) {
    return '$count موضعًا يكسر فتح الملف في Google Docs.';
  }

  @override
  String get errUnbalancedField =>
      'حقول Word غير متوازنة — أرقام الصفحات أو الفهرس ستنكسر.';

  @override
  String get errContentTypesNotFirst =>
      'ترتيب أجزاء الملف غير سليم — بعض البرامج سترفضه.';

  @override
  String get errPartCountMismatch => 'عدد أجزاء المخرج لا يطابق المصدر.';

  @override
  String get errPartNotFound => 'جزء مطلوب غير موجود في المستند.';

  @override
  String get errEncodeFailed => 'تعذّر بناء الملف الناتج.';

  @override
  String errUnmatchedMapping(Object colors) {
    return 'ألوان في الخطة غير موجودة في المستند: $colors';
  }

  @override
  String get cancelPicking => 'إلغاء الالتقاط';

  @override
  String get pickingHint => 'التقاط لون — Esc للإلغاء';

  @override
  String get noColorMatch => 'لا لون مطابق';

  @override
  String get batchOutput => 'مجلد المخرَج';

  @override
  String get batchChoose => 'اختر…';

  @override
  String get batchConfirmSource => 'اقرأ من هذا المجلد';

  @override
  String get batchConfirmOutput => 'اكتب في هذا المجلد';

  @override
  String batchProgress(int done, int total) {
    return '$done من $total';
  }

  @override
  String get batchWritten => 'كُتب';

  @override
  String get batchFailedCount => 'سقط';

  @override
  String get batchUnchanged => 'بلا تغيير';

  @override
  String get batchNeverMatched => 'ألوان في الخطة لم تُطابق أي ملف';

  @override
  String get exportSetTitle => 'تصدير المجموعة';

  @override
  String get exportSetHint =>
      'كل ملفّ بخطّته الفعّالة، والبنية كما هي في الشجرة.';

  @override
  String get exportSetRun => 'صدّر';

  @override
  String get exportThisFile => 'هذا الملفّ';

  @override
  String get exportWholeSet => 'المجموعة كلّها';

  @override
  String get exportOverwrite => 'يُكتب فوق ملفّ قائم';

  @override
  String exportOverwriteCount(int count) {
    return '$count من المسارات مشغولة، ويُكتب فوقها';
  }

  @override
  String get exportRenamedPath => 'مسارٌ تكرّر، فمُيّز برقم';

  @override
  String get exportNoChanges => 'بلا تغيير';

  @override
  String get exportDiskFailed => 'تعذّرت الكتابة على القرص';

  @override
  String get exportSetEmpty => 'لا ملفات في المجموعة.';

  @override
  String tabPosition(int at, int total) {
    return '$at / $total';
  }

  @override
  String get filesEmpty => 'لا ملفات بعد. أضف ملفات أو مجلدًا.';

  @override
  String get filesPanel => 'الملفات';

  @override
  String get looseFiles => 'ملفات مضافة';

  @override
  String get addFiles => 'إضافة ملفات';

  @override
  String get addFolder => 'إضافة مجلد';

  @override
  String get fileLocked => 'مقفل عن الخطة العامّة';

  @override
  String get fileReviewed => 'تمت مراجعته';

  @override
  String get fileProperties => 'خصائص';

  @override
  String get propsTitle => 'خصائص الملفّ';

  @override
  String get propsFormat => 'الصيغة';

  @override
  String get propsSize => 'الحجم';

  @override
  String get propsModified => 'آخر تعديل';

  @override
  String get propsPages => 'الصفحات';

  @override
  String get propsSlides => 'الشرائح';

  @override
  String propsSizeMb(double size) {
    final intl.NumberFormat sizeNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String sizeString = sizeNumberFormat.format(size);

    return '$sizeString م.ب';
  }

  @override
  String propsSizeKb(int size) {
    final intl.NumberFormat sizeNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String sizeString = sizeNumberFormat.format(size);

    return '$sizeString ك.ب';
  }

  @override
  String get propsPlan => 'ما ستفعله الخطة بهذا الملفّ';

  @override
  String get propsColorsLabel => 'ألوان تُبدَّل';

  @override
  String propsColorsValue(int mapped, int total, int spots) {
    final intl.NumberFormat mappedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String mappedString = mappedNumberFormat.format(mapped);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);
    final intl.NumberFormat spotsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String spotsString = spotsNumberFormat.format(spots);

    String _temp0 = intl.Intl.pluralLogic(
      spots,
      locale: localeName,
      other: '$spotsString موضع',
      many: '$spotsString موضع',
      few: '$spotsString مواضع',
      two: 'موضعان',
      one: 'موضع واحد',
    );
    return '$mappedString من $totalString · $_temp0';
  }

  @override
  String get propsNothing => 'لا شيء';

  @override
  String get propsReaches => 'يبلغ';

  @override
  String get propsMarksLabel => 'علامات تُرفع';

  @override
  String propsOf(int part, int total) {
    final intl.NumberFormat partNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String partString = partNumberFormat.format(part);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$partString من $totalString';
  }

  @override
  String localizedCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString';
  }

  @override
  String get propsUnchanged => 'كما هو';

  @override
  String get propsUntouched => 'ألوان لا تمسّها الخطة';

  @override
  String get propsUntouchedHint =>
      'موجودة في محتوى هذا الملفّ وبلا قاعدة تبدّلها.';

  @override
  String get propsAllMapped => 'كل ألوان المحتوى لها قاعدة.';

  @override
  String get formatDocx => 'Word';

  @override
  String get formatPptx => 'PowerPoint';

  @override
  String get formatPdf => 'PDF (ألوان فقط)';

  @override
  String get scopeFileOnly => 'خاصّ بهذا الملفّ';

  @override
  String get scopeFileOnlyOn =>
      'القاعدة على هذا الملفّ وحده. رفعُها ينقلها إلى الخطة العامّة.';

  @override
  String get scopeFileOnlyOff =>
      'القاعدة في الخطة العامّة. وضعُها يحصرها في هذا الملفّ.';

  @override
  String get scopeExcluded => 'مستثنى من الخطة العامّة';

  @override
  String get lockedBanner => 'هذا الملفّ مقفل: الخطة العامّة لا تسري عليه.';

  @override
  String get fileNote => 'ملاحظة';

  @override
  String get fileNoteAdd => 'اكتب ملاحظة';

  @override
  String get fileNoteEdit => 'عدّل الملاحظة';

  @override
  String get fileNoteHint => 'ما يلزم تذكّره عن هذا الملفّ';

  @override
  String get removeFromSet => 'أخرجه من المجموعة';

  @override
  String get fileActions => 'خيارات الملفّ';

  @override
  String get resetFileEdits => 'امحُ تعديلات هذا الملفّ';

  @override
  String get resetGeneralEdits => 'امحُ الخطة العامّة';

  @override
  String get tabMarks => 'التمييز';

  @override
  String get marksTitle => 'علامات النصّ';

  @override
  String get marksHint => 'قلم التمييز وتظليل الخلفية. الرفع لهذا الملف وحده.';

  @override
  String get emptyMarks => 'افتح مستندًا لعرض علاماته.';

  @override
  String get noMarks => 'لا علامات في هذا المستند.';

  @override
  String get markHighlight => 'قلم تمييز';

  @override
  String get markShading => 'تظليل نصّ';

  @override
  String markUsage(int count, Object kind, Object parts) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count موضع',
      many: '$count موضع',
      few: '$count مواضع',
      two: 'موضعان',
      one: 'موضع واحد',
    );
    return '$_temp0 · $kind · $parts';
  }

  @override
  String get liftAll => 'امسح الكل';

  @override
  String get keepAll => 'أعد الكل';

  @override
  String get liftMark => 'امسح';

  @override
  String get markLifted => 'سيُمسح';

  @override
  String get focusedMark => 'علامة متتبَّعة';

  @override
  String get tapMarkHint => 'متابعة العلامة في الصفحة';

  @override
  String get reportMarksLifted => 'علامات رُفعت';

  @override
  String get exportFailed => 'تعذّرت الكتابة';

  @override
  String get exportFailedWhy =>
      'لم يُنشأ ملف. جرّب موضعًا آخر: المستندات أو سطح المكتب.';

  @override
  String get fitSubstitute => 'بديل مطابق';

  @override
  String get fitFallback => 'غير متاح';

  @override
  String get fitFallbackWhy => 'تم استعمال خط التطبيق.';

  @override
  String get fitSubstituteWhy => 'تم استعمال بديل مطابق في المقاسات.';
}
