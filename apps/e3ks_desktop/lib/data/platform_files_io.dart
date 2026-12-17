/// عمليات القرص على سطح المكتب.
library;

import 'dart:io';
import 'dart:typed_data';

import 'openable_files.dart';

/// هل تدعم المنصّة اختيار مجلدات القرص والوصول المباشر إليها؟
const bool supportsLocalFolders = true;

Future<Uint8List> readPathBytes(String path) async =>
    Uint8List.fromList(await File(path).readAsBytes());

bool isDirectoryPath(String path) => Directory(path).existsSync();

List<FoundDocument> findDocumentsInPath(String path) =>
    findDocuments(Directory(path));

DateTime? fileModifiedAt(String path) {
  try {
    final stat = File(path).statSync();
    // `statSync` لا يرمي عند غياب الملفّ بل يُرجع epoch 0 (`1970/01/01`).
    return stat.type == FileSystemEntityType.notFound ? null : stat.modified;
  } on FileSystemException {
    return null;
  }
}

bool fileExistsAt(String directory, String relative) {
  final nativeRelative = relative.replaceAll('/', Platform.pathSeparator);
  return File(
    '$directory${Platform.pathSeparator}$nativeRelative',
  ).existsSync();
}

String? diskErrorMessage(Object error) {
  if (error is FileSystemException) {
    return error.osError?.message ?? error.message;
  }
  return error.toString();
}
