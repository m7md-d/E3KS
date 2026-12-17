/// مزوّد مجلد الخطوط على الويب: غير متاح لأن المتصفّح لا يقرأ مجلدات القرص.
library;

import 'font_fetcher.dart';

final class FolderFontFetcher implements FontFetcher {
  FolderFontFetcher(this.folder);

  final String? Function() folder;

  @override
  Future<FetchResult> fetch(String family) async =>
      (outcome: FetchOutcome.notFound, bytes: null);

  void forgetIndex() {}
}
