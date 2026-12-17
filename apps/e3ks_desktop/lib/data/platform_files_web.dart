/// بدائل عمليات القرص على الويب: المتصفّح يعمل على البايتات لا مسارات القرص.
library;

import 'dart:typed_data';

import 'openable_files.dart';

const bool supportsLocalFolders = false;

Future<Uint8List> readPathBytes(String path) =>
    Future.error(UnsupportedError('Direct disk paths are unavailable on web'));

bool isDirectoryPath(String path) => false;

List<FoundDocument> findDocumentsInPath(String path) => const [];

DateTime? fileModifiedAt(String path) => null;

bool fileExistsAt(String directory, String relative) => false;

String? diskErrorMessage(Object error) => error.toString();
