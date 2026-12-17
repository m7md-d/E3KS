/// شجرة ملفات المجموعة: جذورٌ لا جذر.
///
/// **لماذا جذور** ([`ADR 0005`](../../../../docs/adr/0005-مجموعة-العمل.md) §٥):
/// المجموعة تُبنى من أربعة أبواب — ملفات متعدّدة، ومجلد، وإفلات، وزرّ إضافة
/// — فتخلط مجلدًا كامل البنية بملفاتٍ أُضيفت مفردة. وأربع قواعد تحكمها:
///
/// 1. **ما يُفتح يصير جذرًا.** المجلد جذرٌ باسمه وتحته بنيته؛ والملفات
///    المضافة مفردةً تسكن جذرًا واحدًا بلا بنية. وعرضُ سلسلة `/Users/…` فوق
///    كل ملفّ يملأ العمود بما لا يُقرأ ولا يميّز.
/// 2. **ما يقع تحت جذرٍ مفتوح يُكشَف في موضعه ولا يُكرَّر.**
/// 3. **المجلد الخالي من المدعوم لا يظهر**: الشجرة مشتقّة من مسارات ما
///    فُتح فعلًا، فلا عقدة بلا ورقة تحتها.
/// 4. **الترتيب: المجلدات ثم الملفات، وكلٌّ بالاسم** — على اسمٍ **مطبَّع**،
///    وإلّا رتّبت `compareTo` الخام العربيةَ بنقاط الترميز فبدت عشوائية
///    للقارئ. ولا مقارِن لغويّ في Dart بلا حزمة، والتطبيع يكفي هنا.
library;

/// ملفٌّ مفتوح كما تعرفه الشجرة: مساره، وموضعه في المجموعة.
typedef TreeEntry = ({String path, int index});

sealed class TreeNode {
  const TreeNode();

  /// الاسم المعروض لهذه العقدة.
  String get name;
}

final class FolderNode extends TreeNode {
  const FolderNode(this.name, this.children);

  @override
  final String name;

  final List<TreeNode> children;
}

final class FileNode extends TreeNode {
  const FileNode(this.name, this.index);

  @override
  final String name;

  /// موضع الملفّ في مجموعة العمل.
  final int index;
}

/// جذرٌ في الشجرة: مجلدٌ فُتح، أو حاضنةُ الملفات المفردة.
final class TreeRoot {
  const TreeRoot({required this.name, required this.children, this.directory});

  final String name;
  final List<TreeNode> children;

  /// مسار المجلد الذي فُتح، أو `null` لحاضنة الملفات المفردة.
  final String? directory;
}

String _slash(String path) => path.replaceAll(r'\', '/');

String _trimTrailingSlash(String path) {
  var end = path.length;
  while (end > 1 && path.codeUnitAt(end - 1) == 0x2F) {
    end--;
  }
  return end == path.length ? path : path.substring(0, end);
}

/// اسم الملفّ أو المجلد الأخير، مع دعم فواصل `/` و`\` معًا.
String fileBaseName(String path) {
  final normalized = _trimTrailingSlash(_slash(path));
  final at = normalized.lastIndexOf('/');
  return at < 0 ? normalized : normalized.substring(at + 1);
}

/// الجذور مرتّبةً كما تُطابَق: **الأطول أولًا**.
///
/// مجلدٌ داخل مجلدٍ مفتوحٍ آخر يأخذ ملفّاته، فلا يُنسب الملفّ إلى جدّه
/// ويظهر بمسارٍ أطول مما ينبغي.
List<String> orderedRoots(Iterable<String> directories) =>
    directories.toList()..sort(
      (a, b) => _trimTrailingSlash(
        _slash(b),
      ).length.compareTo(_trimTrailingSlash(_slash(a)).length),
    );

/// موضع الملفّ من الجذور: جذرُه إن كان تحت واحد، ومسارُه النسبي.
///
/// **مرجعٌ واحد للشجرة وللتصدير معًا**: ما يُعرَض تحت «عمل/فرع» يُكتب تحت
/// «عمل/فرع». وقاعدتان تنحرف إحداهما عن الأخرى، فيخرج المخرَج ببنيةٍ غير
/// التي رآها المستخدم. و[roots] مرتّبة بـ[orderedRoots].
({String? root, String relative}) rootedPath(String path, List<String> roots) {
  final normalizedPath = _slash(path);
  for (final root in roots) {
    final normalizedRoot = _trimTrailingSlash(_slash(root));
    if (normalizedPath.startsWith('$normalizedRoot/')) {
      return (
        root: root,
        relative: normalizedPath.substring(normalizedRoot.length + 1),
      );
    }
  }
  return (root: null, relative: fileBaseName(path));
}

/// يبني الشجرة من الملفات المفتوحة والمجلدات التي فُتحت.
///
/// [loose] اسم حاضنة الملفات المفردة — من ملفّ الترجمة، فالمحرّك والبيانات
/// لا يعرفان لغة.
List<TreeRoot> buildFileTree(
  List<TreeEntry> entries,
  Set<String> directories, {
  required String loose,
}) {
  final roots = orderedRoots(directories);

  final grouped = <String?, List<({List<String> parts, int index})>>{};
  for (final entry in entries) {
    final placed = rootedPath(entry.path, roots);
    grouped.putIfAbsent(placed.root, () => []).add((
      parts: placed.relative.split('/'),
      index: entry.index,
    ));
  }

  final result = <TreeRoot>[];
  for (final directory in roots) {
    final items = grouped[directory];
    if (items == null || items.isEmpty) continue;
    result.add(
      TreeRoot(
        name: fileBaseName(directory),
        directory: directory,
        children: _sorted(_build(items)),
      ),
    );
  }
  final individual = grouped[null];
  if (individual != null && individual.isNotEmpty) {
    result.add(TreeRoot(name: loose, children: _sorted(_build(individual))));
  }
  return result;
}

List<TreeNode> _build(List<({List<String> parts, int index})> items) {
  final files = <TreeNode>[];
  final folders = <String, List<({List<String> parts, int index})>>{};

  for (final item in items) {
    if (item.parts.length == 1) {
      files.add(FileNode(item.parts.single, item.index));
      continue;
    }
    folders.putIfAbsent(item.parts.first, () => []).add((
      parts: item.parts.sublist(1),
      index: item.index,
    ));
  }

  return [
    for (final entry in folders.entries)
      FolderNode(entry.key, _sorted(_build(entry.value))),
    ...files,
  ];
}

/// المجلدات ثم الملفات، وكلٌّ بالاسم المطبَّع.
List<TreeNode> _sorted(List<TreeNode> nodes) {
  final folders = [
    for (final node in nodes)
      if (node is FolderNode) node,
  ]..sort(_byName);
  final files = [
    for (final node in nodes)
      if (node is FileNode) node,
  ]..sort(_byName);
  return [...folders, ...files];
}

int _byName(TreeNode a, TreeNode b) {
  final compared = normalizeName(a.name).compareTo(normalizeName(b.name));
  // تساوٍ بعد التطبيع؟ نرجع إلى الخام كي يبقى الترتيب ثابتًا لا عشوائيًّا.
  return compared != 0 ? compared : a.name.compareTo(b.name);
}

/// التشكيل والتطويل يُسقطان، والألف بهمزاتها ألفٌ واحدة.
///
/// بدونها تسبق «إبراهيم» و«أحمد» كلَّ اسمٍ يبدأ بألفٍ عارية، لأن نقاط
/// ترميزها تسبقها — ترتيبٌ صحيحٌ حاسوبيًّا لا يفهمه قارئ.
String normalizeName(String name) {
  final out = StringBuffer();
  for (final rune in name.toLowerCase().runes) {
    final mapped = _folded[rune];
    if (mapped == -1) continue; // يُسقَط
    out.writeCharCode(mapped ?? rune);
  }
  return out.toString();
}

const Map<int, int> _folded = {
  0x0640: -1, // ـ التطويل
  0x064B: -1, 0x064C: -1, 0x064D: -1, // تنوين
  0x064E: -1, 0x064F: -1, 0x0650: -1, // حركات
  0x0651: -1, 0x0652: -1, 0x0670: -1, // شدّة وسكون وألف خنجرية
  0x0622: 0x0627, 0x0623: 0x0627, 0x0625: 0x0627, 0x0671: 0x0627, // آأإٱ ← ا
  0x0649: 0x064A, // ى ← ي
  0x0629: 0x0647, // ة ← ه
};
