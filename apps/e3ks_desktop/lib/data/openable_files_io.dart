/// البحث عن المستندات داخل مجلد على سطح المكتب.
library;

import 'dart:io';

import 'openable_files.dart';

/// يجمع مستندات المجلد وما تحته، مرتّبةً.
///
/// **والقائمة واحدة**: كانت هنا مجموعةٌ ثانية بالنقاط (`.docx`) بجوار
/// [openableExtensions]، وقائمتان تنحرفان عند أوّل صيغةٍ تُضاف.
List<FoundDocument> findDocuments(Directory root) {
  final base = root.absolute.path.replaceFirst(RegExp(r'[/\\]+$'), '');
  final found = <FoundDocument>[];

  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    // `~$` ملفات قفل يكتبها Word، والمخفيّة ليست مستندات المستخدم.
    if (name.startsWith(r'~$') || name.startsWith('.')) continue;
    final dot = name.lastIndexOf('.');
    if (dot < 0) continue;
    final extension = name.substring(dot + 1).toLowerCase();
    if (!openableExtensions.contains(extension)) continue;

    found.add((
      path: entity.absolute.path,
      relative: entity.absolute.path
          .substring(base.length + 1)
          .replaceAll(r'\', '/'),
    ));
  }

  found.sort((a, b) => a.relative.compareTo(b.relative));
  return found;
}
