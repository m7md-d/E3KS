/// جلب الخطوط على الويب.
///
/// المتصفّح لا يسمح بتغيير ترويسة `User-Agent` إلى وكيل قديم، فتُرجع Google
/// Fonts صيغة `woff2` التي لا يقرؤها `FontLoader` في Flutter. نُعلن العجز
/// بوضوح (`00` §5) فتبقى الخطوط المشحونة والبدائل ورفع خطّ من الجهاز عاملة.
library;

import 'font_fetcher.dart';

Future<FetchResult> fetchGoogleFontPlatform(String family) async =>
    (outcome: FetchOutcome.notFound, bytes: null);
