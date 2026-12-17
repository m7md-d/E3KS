/// جلب ملفّ خطٍّ من Google Fonts عبر `HttpClient` على سطح المكتب.
library;

import 'dart:io';
import 'dart:typed_data';

import 'font_fetcher.dart';

/// وكيل قديم عمدًا: Google تُرجع `woff2` للمتصفّحات الحديثة، و`ttf` لما
/// دونها. وFlutter لا يقرأ `woff2`.
const String _legacyAgent = 'Mozilla/4.0';

const Duration _timeout = Duration(seconds: 20); // e3ks:not-motion

Future<FetchResult> fetchGoogleFontPlatform(String family) async {
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    // Word يكتب اسم النمط داخل اسم العائلة («IBM Plex Sans Light»)، وGoogle
    // تعرف العائلة وحدها. نجرّب المكتوب أولًا ثم المجرَّد من لاحقة النمط.
    var url = await _resolveTtfUrl(client, family);
    final bare = familyWithoutStyleSuffix(family);
    if (url == null && bare != null) {
      url = await _resolveTtfUrl(client, bare);
    }
    if (url == null) return (outcome: FetchOutcome.notFound, bytes: null);

    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != 200) {
      return (outcome: FetchOutcome.failed, bytes: null);
    }

    final chunks = <int>[];
    await for (final chunk in response) {
      chunks.addAll(chunk);
    }
    final bytes = Uint8List.fromList(chunks);
    // فحص بسيط: كل TTF/OTF يبدأ بتوقيع معروف.
    if (!_looksLikeFont(bytes)) {
      return (outcome: FetchOutcome.failed, bytes: null);
    }
    return (outcome: FetchOutcome.fetched, bytes: bytes);
  } on SocketException {
    return (outcome: FetchOutcome.offline, bytes: null);
  } on Object {
    return (outcome: FetchOutcome.failed, bytes: null);
  } finally {
    client.close(force: true);
  }
}

/// يسأل واجهة الأنماط عن رابط الملفّ، ويستخرجه من `src: url(...)`.
Future<String?> _resolveTtfUrl(HttpClient client, String family) async {
  final encoded = Uri.encodeComponent(family.trim());
  final uri = Uri.parse(
    'https://fonts.googleapis.com/css2?family=$encoded:wght@400',
  );

  final request = await client.getUrl(uri);
  request.headers.set(HttpHeaders.userAgentHeader, _legacyAgent);
  final response = await request.close().timeout(_timeout);

  // 400 من هذه الواجهة تعني «لا عائلة بهذا الاسم».
  if (response.statusCode != 200) return null;

  final body = await response.transform(const SystemEncoding().decoder).join();

  return ttfUrlFromCss(body);
}

bool _looksLikeFont(Uint8List bytes) {
  if (bytes.length < 4) return false;
  final tag = bytes.sublist(0, 4);
  const ttf = [0x00, 0x01, 0x00, 0x00];
  const otto = [0x4F, 0x54, 0x54, 0x4F]; // 'OTTO'
  const true_ = [0x74, 0x72, 0x75, 0x65]; // 'true'
  for (final signature in [ttf, otto, true_]) {
    var ok = true;
    for (var i = 0; i < 4; i++) {
      if (tag[i] != signature[i]) ok = false;
    }
    if (ok) return true;
  }
  return false;
}
