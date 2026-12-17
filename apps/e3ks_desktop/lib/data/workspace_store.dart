/// حالة مساحة العمل: المستند المفتوح، وخطة التبديل، والمعاينة الناتجة.
///
/// `ChangeNotifier` من نواة Flutter — بلا حزمة إدارة حالة. التطبيق يحمل
/// مستندًا واحدًا وخطة واحدة، وإضافة إطار عمل هنا دَيْن بلا مقابل.
library;

import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:flutter/foundation.dart';

import 'document_loader.dart';
import 'file_tree.dart';
import 'identity.dart';
import 'set_exporter.dart';
import 'style_edits.dart';

enum WorkspaceTab { colors, fonts, marks, identities }

/// أين يُكتب التعديل: قاعدةً تسري على المجموعة، أم استثناءً لهذا الملفّ.
///
/// **والافتراض يقرّره السياق لا المخزَن** (`ADR 0005` §٢): من فتح مجلدًا
/// فالشائع عنده ما يسري على ملفاته كلّها، ومن فتح ملفًّا واحدًا فلا معنى
/// للعموم عنده.
enum EditScope { general, file }

/// ملفٌّ في مجموعة العمل، ومعه ما قرّره المستخدم له.
///
/// **وهو في المجموعة لا في الشريط.** الشريط يعرض ما فُتح منه للنظر، والشجرة
/// تعرض المجموعة كلّها — كما في محرّرات الأكواد: إغلاق تبويبٍ لا يُخرج ملفَّه
/// من المشروع.
class SetFile {
  SetFile(this.document);

  /// **يُستبدَل مرّةً واحدة**: يُفتح بأوّل صفحات المعاينة ثم يحلّ محلّها
  /// المستندُ كاملًا حين يجهز. ما عداه ثابت.
  LoadedDocument document;

  /// ما زالت بقيّة الصفحات قيد الاستخراج.
  bool previewPartial = true;

  /// الفحص جارٍ ولم تصل حصيلته بعد.
  bool inspecting = true;

  /// ما قرّره المستخدم لهذا الملفّ وحده. يفوز على العامّ دائمًا.
  final StyleEdits own = StyleEdits();

  /// **مقفلٌ عن العامّ.** لا تسري عليه القواعد العامّة، ويبقى على ما قرّره
  /// له صاحبه. **ويُصدَّر مع البقيّة**: القفل يستثني من التعديل لا من الكتابة.
  bool locked = false;

  /// راجعه المستخدم. **قرارٌ منه لا ملاحظةٌ من الفحص**، والعائلتان لا
  /// تختلطان في العرض (`ADR 0005` §٤).
  bool reviewed = false;

  /// ملاحظة يكتبها المستخدم على الملفّ.
  String? note;

  DocumentPreview? cachedPreview;
  int cachedPlanHash = -1;

  /// اللون المتتبَّع في هذا الملف. لكل تبويب تتبّعه، فلا يقفز التركيز عند
  /// التنقّل بين الملفات.
  HexColor? focused;

  /// العلامة المتتبَّعة. **واحدٌ يُتتبَّع في كل مرّة**: لونٌ وعلامة معًا
  /// يعنيان شريطَي تتبّع فوق الورقة، وتمييزين متنافسين على المقطع نفسه.
  TextMark? focusedMark;

  /// الخطة الفعّالة: العامّة ثم الخاصّة فوقها، ما لم يكن الملفّ مقفلًا.
  StylePlan planWith(StyleEdits general) =>
      resolvePlan(locked ? null : general, own);
}

class WorkspaceStore extends ChangeNotifier {
  /// المجموعة كلّها. تظهر في الشجرة.
  final List<SetFile> _files = [];

  /// ما فُتح منها في الشريط، بترتيب فتحه. **مؤشّرات إلى [_files]**، فإغلاق
  /// تبويبٍ يحذف من هنا وحده.
  final List<int> _open = [];

  /// القواعد التي تسري على كل ملفات المجموعة، إلا المقفل منها.
  final StyleEdits _general = StyleEdits();

  /// المجلدات التي فُتحت. تصير جذورًا في الشجرة، ويُنسب إليها ما تحتها.
  final Set<String> _directories = {};

  int _active = -1;
  LoadFailure? _failure;
  bool _busy = false;

  WorkspaceTab _tab = WorkspaceTab.colors;
  bool _onlyChanged = true;
  bool _showAfter = true;

  /// المجموعة كلّها — للشجرة.
  List<SetFile> get files => List.unmodifiable(_files);

  /// ما فُتح في الشريط، مؤشّراتٍ إلى [files].
  List<int> get openTabs => List.unmodifiable(_open);

  /// موضع الملفّ النشط في المجموعة.
  int get activeIndex => _active;

  /// موضعه في الشريط — «٣ / ٧» تُقرأ منه.
  int get activeTab => _open.indexOf(_active);

  SetFile? get current =>
      _active >= 0 && _active < _files.length ? _files[_active] : null;

  LoadedDocument? get document => current?.document;
  LoadFailure? get failure => _failure;
  bool get busy => _busy;

  /// المستند معروض وبقيّة صفحاته في الطريق — تعرضه الواجهة إشعارًا هادئًا.
  bool get previewPartial => current?.previewPartial ?? false;

  /// الصفحة معروضة والفحص جارٍ — اللوحات تقول ذلك ولا تبقى بيضاء.
  bool get inspecting => current?.inspecting ?? false;
  bool get hasDocument => current != null;
  InspectionReport? get report => current?.document.report;

  /// ألوان المستندات الأخرى المفتوحة — أساس «خذ الهوية من ملف ثانٍ».
  List<ColorUsage> otherDocumentColors() {
    final result = <ColorUsage>[];
    for (var i = 0; i < _files.length; i++) {
      if (i == _active) continue;
      final report = _files[i].document.report;
      if (report != null) result.addAll(report.contentColors);
    }
    return result;
  }

  /// الملفات الأخرى المفتوحة، بأسمائها — مصدر الهويات الجاهزة.
  List<({int index, String fileName})> otherDocuments() => [
    for (var i = 0; i < _files.length; i++)
      if (i != _active) (index: i, fileName: _files[i].document.fileName),
  ];

  /// المجلدات التي فُتحت — جذور الشجرة، وجذور بنية المخرَج معها.
  Set<String> get directories => Set.unmodifiable(_directories);

  /// ملفات المجموعة، كلٌّ بخطّته الفعّالة وموضعه في المخرَج.
  ///
  /// **البنية كما تُعرَض**: ما يظهر تحت «عمل/فرع» في الشجرة يُكتب تحت
  /// «عمل/فرع» في المخرَج، بنفس دالّة النسبة لا بقاعدةٍ ثانية.
  ///
  /// **ومسارٌ تكرّر يُميَّز برقم**: ملفّان باسمٍ واحد من جذرين مختلفين
  /// يقعان على مسارٍ واحد، فيكتب أحدهما فوق الآخر بلا أن يُقال. والتمييز
  /// هنا لا في الكتابة، فيراه المستخدم في شاشة المراجعة قبل أن يقع.
  List<ExportJob> exportJobs() {
    final roots = orderedRoots(_directories);
    final taken = <String, int>{};
    final jobs = <ExportJob>[];

    for (final file in _files) {
      final path = file.document.path;
      var relative = rootedPath(path, roots).relative;
      final seen = taken.update(relative, (n) => n + 1, ifAbsent: () => 1);
      if (seen > 1) relative = _numbered(relative, seen);
      jobs.add((
        source: path,
        relative: relative,
        name: file.document.fileName,
        plan: file.planWith(_general),
      ));
    }
    return jobs;
  }

  static String _numbered(String relative, int n) {
    final dot = relative.lastIndexOf('.');
    return dot <= 0
        ? '$relative ($n)'
        : '${relative.substring(0, dot)} ($n)${relative.substring(dot)}';
  }

  /// شجرة المجموعة. [loose] اسم حاضنة الملفات المفردة، من ملفّ الترجمة.
  List<TreeRoot> fileTree(String loose) => buildFileTree(
    [
      for (var i = 0; i < _files.length; i++)
        (path: _files[i].document.path, index: i),
    ],
    _directories,
    loose: loose,
  );

  /// يسجّل مجلدًا فُتح، فيصير جذرًا تُنسب إليه ملفاته.
  void addDirectory(String path) {
    if (!_directories.add(path)) return;
    notifyListeners();
  }

  LoadedDocument? documentAt(int index) =>
      index >= 0 && index < _files.length ? _files[index].document : null;

  /// اللون المتتبَّع: يُبرَز في المعاينة، ويُتنقَّل بين مواضعه، ويُمرَّر
  /// إليه في قائمة الألوان.
  ///
  /// **هذا هو الجسر بين اللوحتين.** كان المستخدم يرى لونًا في الصفحة ثم
  /// يبحث عنه في قائمة من ثلاثين لونًا بالرقم السداسي. الآن يضغط عليه.
  HexColor? get focusedColor => current?.focused;

  /// يتتبّع لونًا، أو يرفع التتبّع عنه إن كان متتبَّعًا.
  ///
  /// ويفتح تبويب الألوان: من ضغط لونًا في الصفحة يريد أن يفعل به شيئًا،
  /// وتركُه ينظر إلى تبويب الخطوط يُضيّع الضغطة.
  void focusColor(HexColor? color) {
    final tab = current;
    if (tab == null) return;
    final resolved = color == null ? null : _sourceOf(tab, color);
    tab.focused = (resolved == null || resolved == tab.focused)
        ? null
        : resolved;
    if (tab.focused != null) {
      tab.focusedMark = null;
      _tab = WorkspaceTab.colors;
    }
    notifyListeners();
  }

  /// العلامة المتتبَّعة، بنفس بروتوكول اللون: تُبرَز في الصفحة، ويُتنقَّل
  /// بين مواضعها، ويُمرَّر إليها في قائمة العلامات.
  TextMark? get focusedMark => current?.focusedMark;

  void focusMark(TextMark? mark) {
    final tab = current;
    if (tab == null) return;
    tab.focusedMark = (mark == null || mark == tab.focusedMark) ? null : mark;
    if (tab.focusedMark != null) {
      tab.focused = null;
      _tab = WorkspaceTab.marks;
    }
    notifyListeners();
  }

  /// يردّ اللون إلى أصله في المستند.
  ///
  /// **خللٌ حقيقي كان هنا:** في عرض «بعد» تحمل الصفحة ألوان البدائل، وقائمة
  /// الألوان مفهرسة بألوان **المصدر**. فالضغط على لون بديل كان يطلب تتبّع
  /// لونٍ لا صفَّ له، فلا يحدث شيء. نردّه إلى مصدره فيجد صفّه.
  HexColor? _sourceOf(SetFile tab, HexColor color) {
    final resolved = tab.planWith(_general).colors;
    if (resolved.containsKey(color)) return color;
    for (final entry in resolved.entries) {
      if (entry.value == color) return entry.key;
    }
    return color;
  }

  WorkspaceTab get tab => _tab;
  bool get onlyChanged => _onlyChanged;
  bool get showAfter => _showAfter;

  /// **ما يُعرَض للمستخدم هو الخطة الفعّالة**، لا إحدى طبقتيها: هو يرى ملفَّه
  /// كما سيخرج، والطبقتان تفصيلٌ في كيفية بنائها.
  Map<HexColor, HexColor> get colorMap => Map.unmodifiable(plan.colors);
  Set<TextMark> get liftedMarks => Set.unmodifiable(plan.removeMarks);
  String? get latinFont => plan.fonts?.latin;
  String? get arabicFont => plan.fonts?.arabic;
  Set<String> get preserveFonts => Set.unmodifiable(plan.preserveFonts);

  /// هل هذه القاعدة عامّة أم استثناءٌ لهذا الملفّ؟ تعرضه الواجهة على
  /// القاعدة نفسها لحظة كتابتها.
  bool isFileSpecific(HexColor from) =>
      current?.own.colors.containsKey(from) ?? false;

  /// **استثناءٌ صريح**: الملفّ يقول «هذا اللون يبقى» ردًّا على قاعدة عامّة
  /// تشمله. يختلف عن غياب القاعدة، والواجهة تسمّيه لئلّا يبدو صفًّا لم يُمَس.
  bool isColorExcluded(HexColor from) {
    final own = current?.own.colors;
    return own != null && own.containsKey(from) && own[from] == null;
  }

  bool isFontSpecific({required bool latin}) =>
      (latin ? current?.own.latinFont : current?.own.arabicFont) != null;

  bool isMarkSpecific(TextMark mark) =>
      current?.own.liftedMarks.contains(mark) ?? false;

  /// للمجموعة أكثر من ملفّ، فللطبقتين معنًى يُعرَض.
  ///
  /// **وبملفٍّ واحد لا يُعرَض شيء منهما**: مربّعٌ يقول «خاصّ بهذا الملفّ» وليس
  /// في المجموعة غيره سؤالٌ بلا جواب.
  bool get canScope => _files.length > 1;

  /// في الطبقة العامّة قرارات — يعرضه زرّ المحو ليقول أيّهما يمحو.
  bool get hasGeneralEdits => !_general.isEmpty;

  /// أين يُكتب تعديلٌ **جديد** ما لم يُقل غير ذلك (`ADR 0005` §٢).
  ///
  /// **عامٌّ حيث للعموم معنى**: من فتح أربعين ملفًا فالشائع عنده ما يسري
  /// عليها كلّها. **والمقفل يكتب لنفسه دائمًا**: قاعدةٌ عامّة تُكتب من شاشته
  /// لا تسري عليه، فيرى المستخدم تعديلًا بلا أثر ولا يعرف لماذا.
  EditScope get defaultScope => canScope && !(current?.locked ?? false)
      ? EditScope.general
      : EditScope.file;

  /// أين يُكتب تعديل هذا اللون: **حيث تسكن قاعدته** إن كانت له قاعدة، وإلّا
  /// فحيث يقول [defaultScope].
  ///
  /// **وبلا هذا يُكتب التعديل في طبقةٍ ويُمحى من أخرى**: رفعُ قاعدةٍ خاصّة
  /// بافتراضٍ عامّ يمحو من العامّة ما ليس فيها، فلا يتغيّر شيء على الشاشة.
  EditScope scopeForColor(HexColor from) {
    if (isFileSpecific(from)) return EditScope.file;
    return _general.colors.containsKey(from) ? EditScope.general : defaultScope;
  }

  EditScope scopeForFont({required bool latin}) {
    if (isFontSpecific(latin: latin)) return EditScope.file;
    final general = latin ? _general.latinFont : _general.arabicFont;
    return general != null ? EditScope.general : defaultScope;
  }

  EditScope scopeForMark(TextMark mark) {
    if (isMarkSpecific(mark)) return EditScope.file;
    return _general.liftedMarks.contains(mark)
        ? EditScope.general
        : defaultScope;
  }

  EditScope scopeForPreserved(String font) {
    if (current?.own.preserveFonts.contains(font) ?? false) {
      return EditScope.file;
    }
    return _general.preserveFonts.contains(font)
        ? EditScope.general
        : defaultScope;
  }

  /// الملفّ مقفلٌ عن الخطة العامّة.
  bool get locked => current?.locked ?? false;
  bool get reviewed => current?.reviewed ?? false;
  String? get note => current?.note;

  /// عدد التغييرات في المستند النشط — يظهر في الشريط العلوي.
  int get changeCount =>
      plan.colors.length +
      plan.removeMarks.length +
      (plan.fonts?.latin != null ? 1 : 0) +
      (plan.fonts?.arabic != null ? 1 : 0);

  bool get hasChanges => changeCount > 0;

  /// في المجموعة ما يستحقّ الكتابة. **غير [hasChanges]**: هي عن الملفّ
  /// المعروض، وقد يكون بلا تغيير بينما لغيره في المجموعة تغييرات.
  bool get anyChanges {
    for (var i = 0; i < _files.length; i++) {
      if (changeCountAt(i) > 0) return true;
    }
    return false;
  }

  StylePlan get plan => current?.planWith(_general) ?? const StylePlan();

  StylePlan planFor(int index) => index >= 0 && index < _files.length
      ? _files[index].planWith(_general)
      : const StylePlan();

  /// عدد تغييرات ملفٍّ بعينه — يظهر على تبويبه وفي شجرة الملفات.
  int changeCountAt(int index) {
    final resolved = planFor(index);
    return resolved.colors.length +
        resolved.removeMarks.length +
        (resolved.fonts?.latin != null ? 1 : 0) +
        (resolved.fonts?.arabic != null ? 1 : 0);
  }

  /// المعاينة بعد تطبيق الخطة، محسوبة عند الحاجة ومحفوظة لكل تبويب.
  DocumentPreview? get previewAfter {
    final tab = current;
    if (tab == null) return null;
    final hash = _planHash;
    if (tab.cachedPreview != null && tab.cachedPlanHash == hash) {
      return tab.cachedPreview;
    }
    tab.cachedPreview = restylePreview(
      tab.document.preview,
      tab.planWith(_general),
    );
    tab.cachedPlanHash = hash;
    return tab.cachedPreview;
  }

  int get _planHash {
    final tab = current;
    if (tab == null) return -1;
    // **البصمة على الخطة الفعّالة**: تغيّرُ العامّة يمسّ هذا الملفّ كتغيّر
    // خاصّته، وحصرُها في الخاصّة يُبقي معاينةً محفوظة لا تعرف أنها بطلت.
    final resolved = tab.planWith(_general);
    return Object.hashAll([
      for (final entry in resolved.colors.entries) entry.key.value,
      for (final entry in resolved.colors.entries) entry.value.value,
      for (final mark in resolved.removeMarks) mark.toString(),
      resolved.fonts?.latin,
      resolved.fonts?.arabic,
      resolved.preserveFonts.length,
      tab.locked,
    ]);
  }

  Future<void> open(String path, String fileName, Uint8List bytes) async {
    // الملف نفسه في المجموعة؟ ننتقل إليه فورًا بدل إعادة فكّه وتحليله.
    final existing = _files.indexWhere((t) => t.document.path == path);
    if (existing >= 0) {
      _failure = null;
      selectDocument(existing);
      return;
    }

    _busy = true;
    _failure = null;
    notifyListeners();

    final result = await loadDocument(path, fileName, bytes);
    _busy = false;
    if (result.failure != null) {
      _failure = result.failure;
      notifyListeners();
      return;
    }

    // قد يُفتح المسار نفسه بالتوازي أثناء التحميل — لا نكرّره.
    final raced = _files.indexWhere((t) => t.document.path == path);
    if (raced >= 0) {
      selectDocument(raced);
      return;
    }

    final tab = SetFile(result.document!);
    _files.add(tab);
    _active = _files.length - 1;
    _open.add(_active);
    notifyListeners();

    // **الصفحة معروضة الآن؛ الباقي يلحق بترتيب ما يُرى.** اللوحات أوّلًا
    // لأن المستخدم ينظر إليها بعد الصفحة، ثم بقيّة الصفحات.
    await _completeInspection(tab, bytes);
    await _completePreview(tab, bytes);
  }

  Future<void> _completeInspection(SetFile tab, Uint8List bytes) async {
    final report = await loadInspection(bytes);
    // أُغلق التبويب أثناء الفحص؟ لا شيء يُحدَّث.
    if (!_files.contains(tab)) return;
    tab.inspecting = false;
    if (report == null) {
      notifyListeners();
      return;
    }
    tab.document = tab.document.withReport(report);
    // الخطوط أحادية العرض تُحمى تلقائيًا، والمستخدم يرى ذلك ويستطيع تغييره.
    for (final font in report.monospacedCandidates) {
      tab.own.preserveFonts.add(font.name);
    }
    notifyListeners();
  }

  Future<void> _completePreview(SetFile tab, Uint8List bytes) async {
    final full = await loadFullPreview(bytes);
    // أُغلق التبويب أثناء الاستخراج؟ لا شيء يُحدَّث.
    if (full == null || !_files.contains(tab)) return;
    tab.document = tab.document.withPreview(full);
    tab.previewPartial = false;
    // المعاينة المحفوظة بُنيت على الأوائل، فتسقط.
    tab.cachedPreview = null;
    tab.cachedPlanHash = -1;
    notifyListeners();
  }

  /// يختار ملفًّا من المجموعة، **ويفتحه في الشريط إن لم يكن مفتوحًا**.
  void selectDocument(int index) {
    if (index < 0 || index >= _files.length) return;
    if (!_open.contains(index)) _open.add(index);
    if (index == _active) {
      notifyListeners();
      return;
    }
    _active = index;
    notifyListeners();
  }

  /// يُغلق تبويبًا. **الملفّ يبقى في المجموعة** وفي الشجرة — إغلاق التبويب
  /// إخفاءٌ من النظر لا إخراجٌ من العمل.
  void closeTab([int? index]) {
    final at = index ?? _active;
    final position = _open.indexOf(at);
    if (position < 0) return;
    _open.removeAt(position);
    _failure = null;
    if (at != _active) {
      notifyListeners();
      return;
    }
    // ننتقل إلى جار التبويب المُغلَق، وإلّا فلا نشِط.
    _active = _open.isEmpty ? -1 : _open[position.clamp(0, _open.length - 1)];
    notifyListeners();
  }

  /// يُخرج ملفًّا من المجموعة كلّها. **الإخراج تامّ** ولا حالة بين بين
  /// (`ADR 0005` §١): المقفل داخلها ويُصدَّر، والمُخرَج ليس فيها.
  void removeFile(int index) {
    if (index < 0 || index >= _files.length) return;
    _files.removeAt(index);
    _open
      ..removeWhere((i) => i == index)
      // ما بعد المحذوف انزاح موضعه.
      ..setAll(0, [
        for (final i in _open)
          if (i > index) i - 1 else i,
      ]);
    if (_active == index) {
      _active = _open.isEmpty ? -1 : _open.first;
    } else if (_active > index) {
      _active--;
    }
    _failure = null;
    notifyListeners();
  }

  /// يمحو ما قرّره المستخدم. [scope] يحدّد أي طبقة تُمحى.
  ///
  /// **والعامّة تُمحى للمجموعة كلّها**، فتُسقط معاينات كل الملفات لا الحاليَّ
  /// وحده.
  void resetChanges([EditScope scope = EditScope.file]) {
    if (scope == EditScope.general) {
      _general.clear();
      _invalidateAll();
      return;
    }
    current?.own.clear();
    _invalidate();
  }

  /// يرفع علامة عن النصّ أو يعيدها.
  ///
  /// **الرفع قرار ملفٍّ لا هوية**: الهوية تصف ألوانًا وخطوطًا، وأثرُ لصقٍ
  /// في ملفٍّ بعينه لا يوصف في هوية تُطبَّق على غيره.
  void liftMark(
    TextMark mark,
    bool lifted, [
    EditScope scope = EditScope.file,
  ]) {
    final edits = _editsFor(scope);
    if (edits == null) return;
    if (lifted) {
      edits.liftedMarks.add(mark);
    } else {
      edits.liftedMarks.remove(mark);
    }
    _invalidateFor(scope);
  }

  /// يرفع كل علامات المستند دفعةً واحدة، أو يعيدها كلّها.
  void liftAllMarks(bool lifted, [EditScope scope = EditScope.file]) {
    final tab = current;
    final edits = _editsFor(scope);
    if (tab == null || edits == null) return;
    // نمسّ علامات هذا المستند وحدها: في الطبقة العامّة لا نمسح علامات
    // ملفات أخرى في المجموعة.
    final marks = [
      for (final usage in tab.document.report?.marks ?? const <MarkUsage>[])
        usage.mark,
    ];
    if (lifted) {
      edits.liftedMarks.addAll(marks);
    } else {
      edits.liftedMarks.removeAll(marks);
    }
    _invalidateFor(scope);
  }

  /// يبدّل لونًا. [scope] يقرّر أتسري القاعدة على المجموعة أم على هذا الملفّ.
  ///
  /// **ورفعُ التبديل عن لونٍ تحكمه قاعدة عامّة ليس حذفًا بل استثناء**: يُسجَّل
  /// في الطبقة الخاصّة بقيمة `null`، فيقول «هذا الملفّ يُبقيه» بدل أن يعود
  /// إلى العامّة صامتًا.
  void mapColor(
    HexColor from,
    HexColor? to, [
    EditScope scope = EditScope.file,
  ]) {
    final edits = _editsFor(scope);
    if (edits == null) return;
    final clearing = to == null || to == from;

    if (scope == EditScope.general) {
      if (clearing) {
        edits.colors.remove(from);
      } else {
        edits.colors[from] = to;
      }
      _invalidateAll();
      return;
    }

    if (!clearing) {
      edits.colors[from] = to;
    } else if (_general.colors[from] != null) {
      edits.colors[from] = null; // استثناءٌ صريح من قاعدةٍ عامّة
    } else {
      edits.colors.remove(from);
    }
    _invalidate();
  }

  /// يُلغي استثناء الملفّ فيعود اللون إلى ما تقوله القاعدة العامّة.
  void clearFileColor(HexColor from) {
    if (current?.own.colors.remove(from) == null) return;
    _invalidate();
  }

  /// ينقل قاعدة لونٍ بين الطبقتين — وهو ما يفعله المربّع على القاعدة نفسها.
  ///
  /// **نقلٌ لا نسخ.** «خاصّ بهذا الملفّ» يعني أن غيره لا يناله، فتخرج
  /// القاعدة من العامّة. ونسخُها إبقاءٌ لها على الأربعين، فيصير المربّع
  /// زينةً لا فعلًا.
  ///
  /// **والاستثناء الصريح رفعُه عودةٌ لا نقل**: `null` قولٌ لا قيمة، ورفعُه
  /// يُسلّم اللون للقاعدة العامّة كما كان.
  void setColorScope(HexColor from, EditScope to) {
    final tab = current;
    if (tab == null) return;
    final specific = tab.own.colors.containsKey(from);
    if (specific == (to == EditScope.file)) return;

    if (to == EditScope.file) {
      final value = _general.colors[from];
      if (value == null) return; // لا قاعدة عامّة تُنقَل
      _general.colors.remove(from);
      tab.own.colors[from] = value;
    } else {
      final value = tab.own.colors.remove(from);
      if (value != null) _general.colors[from] = value;
    }
    _invalidateAll();
  }

  void setFontScope({required bool latin, required EditScope to}) {
    final own = current?.own;
    if (own == null) return;
    final mine = latin ? own.latinFont : own.arabicFont;
    if ((mine != null) == (to == EditScope.file)) return;

    if (to == EditScope.file) {
      final value = latin ? _general.latinFont : _general.arabicFont;
      if (value == null) return;
      if (latin) {
        own.latinFont = value;
        _general.latinFont = null;
      } else {
        own.arabicFont = value;
        _general.arabicFont = null;
      }
    } else if (latin) {
      _general.latinFont = mine;
      own.latinFont = null;
    } else {
      _general.arabicFont = mine;
      own.arabicFont = null;
    }
    _invalidateAll();
  }

  void setMarkScope(TextMark mark, EditScope to) {
    final own = current?.own;
    if (own == null) return;
    final moved = to == EditScope.file
        ? _general.liftedMarks.remove(mark)
        : own.liftedMarks.remove(mark);
    if (!moved) return;
    (to == EditScope.file ? own.liftedMarks : _general.liftedMarks).add(mark);
    _invalidateAll();
  }

  void setPreservedScope(String font, EditScope to) {
    final own = current?.own;
    if (own == null) return;
    final moved = to == EditScope.file
        ? _general.preserveFonts.remove(font)
        : own.preserveFonts.remove(font);
    if (!moved) return;
    (to == EditScope.file ? own.preserveFonts : _general.preserveFonts).add(
      font,
    );
    _invalidateAll();
  }

  StyleEdits? _editsFor(EditScope scope) =>
      scope == EditScope.general ? _general : current?.own;

  void _invalidateFor(EditScope scope) =>
      scope == EditScope.general ? _invalidateAll() : _invalidate();

  /// يُسقط معاينات كل الملفات: القاعدة العامّة تمسّها جميعًا.
  void _invalidateAll() {
    for (final tab in _files) {
      tab.cachedPreview = null;
      tab.cachedPlanHash = -1;
    }
    notifyListeners();
  }

  /// يقفل ملفًّا عن الخطة العامّة أو يفتحه.
  void setLocked(int index, bool value) {
    if (index < 0 || index >= _files.length) return;
    _files[index].locked = value;
    _files[index].cachedPreview = null;
    _files[index].cachedPlanHash = -1;
    notifyListeners();
  }

  /// علامة «راجعته» — قرارُ المستخدم، لا ملاحظةُ الفحص.
  void setReviewed(int index, bool value) {
    if (index < 0 || index >= _files.length) return;
    _files[index].reviewed = value;
    notifyListeners();
  }

  void setNote(int index, String? value) {
    if (index < 0 || index >= _files.length) return;
    _files[index].note = (value == null || value.trim().isEmpty) ? null : value;
    notifyListeners();
  }

  void setLatinFont(String? name, [EditScope scope = EditScope.file]) {
    _editsFor(scope)?.latinFont = (name == null || name.isEmpty) ? null : name;
    _invalidateFor(scope);
  }

  void setArabicFont(String? name, [EditScope scope = EditScope.file]) {
    _editsFor(scope)?.arabicFont = (name == null || name.isEmpty) ? null : name;
    _invalidateFor(scope);
  }

  void togglePreserved(
    String font,
    bool preserved, [
    EditScope scope = EditScope.file,
  ]) {
    final edits = _editsFor(scope);
    if (edits == null) return;
    if (preserved) {
      edits.preserveFonts.add(font);
    } else {
      edits.preserveFonts.remove(font);
    }
    _invalidateFor(scope);
  }

  void selectTab(WorkspaceTab value) {
    _tab = value;
    notifyListeners();
  }

  void setOnlyChanged(bool value) {
    _onlyChanged = value;
    notifyListeners();
  }

  void setShowAfter(bool value) {
    _showAfter = value;
    notifyListeners();
  }

  /// يطبّق هوية محفوظة: يوزّع ألوانها على ألوان المستند بأقرب إضاءة.
  ///
  /// المطابقة بالإضاءة تحفظ بنية الفاتح والداكن، فيبقى النصّ مقروءًا
  /// ولا ينقلب عنوان داكن إلى خلفية فاتحة.
  /// و[scope] يقرّر أتصير الهوية قاعدةً للمجموعة أم لهذا الملفّ وحده. وهي
  /// **أوّل ما يُطبَّق على مجلد**، فحصرُها في ملفٍّ واحد يُبطل معناها.
  void applyIdentity(Identity identity, [EditScope scope = EditScope.file]) {
    final tab = current;
    final edits = _editsFor(scope);
    if (tab == null ||
        edits == null ||
        (identity.colors.isEmpty && identity.map.isEmpty)) {
      return;
    }

    // في الطبقة العامّة تشمل الهوية ألوان كل ملفات المجموعة غير المقفلة،
    // فتصل قواعد `identity.map` الصريحة إلى الملفات الأخرى لا النشط وحده.
    final targets = scope == EditScope.general
        ? [
            for (final file in _files)
              if (!file.locked && file.document.report != null)
                ...file.document.report!.contentColors,
          ]
        : (tab.document.report?.contentColors ?? const <ColorUsage>[]);
    if (targets.isEmpty) return;

    final seen = <HexColor>{};
    for (final usage in targets) {
      if (!seen.add(usage.color)) continue;
      // **القاعدة الصريحة تسبق كل ترجيح**، وتسبق حارس المحايدين معه: من
      // كتب «هذا اللون يصير ذاك» قصده، ولا يُردّ عليه قصدُه بتخمين. وهي
      // التي تجعل الملف الحادي والأربعين يخرج مطابقًا لما قبله.
      final explicit = identity.map[usage.color];
      if (explicit != null) {
        edits.colors[usage.color] = explicit;
        continue;
      }
      if (identity.colors.isEmpty) continue;

      // الأبيض والأسود مرجعان محايدان: تبديلهما يقلب المستند رأسًا على عقب.
      if (usage.color.value == '#FFFFFF' || usage.color.value == '#000000') {
        continue;
      }
      var best = identity.colors.first;
      var bestGap = double.infinity;
      for (final candidate in identity.colors) {
        final gap =
            (candidate.hex.relativeLuminance - usage.color.relativeLuminance)
                .abs();
        if (gap < bestGap) {
          bestGap = gap;
          best = candidate;
        }
      }
      edits.colors[usage.color] = best.hex;
    }

    edits.latinFont = identity.latinFont ?? edits.latinFont;
    edits.arabicFont = identity.arabicFont ?? edits.arabicFont;
    edits.preserveFonts.addAll(identity.preserveFonts);
    _invalidateFor(scope);
  }

  void _invalidate() {
    current?.cachedPreview = null;
    current?.cachedPlanHash = -1;
    notifyListeners();
  }
}
