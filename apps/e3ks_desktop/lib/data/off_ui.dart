/// تشغيل عمل ثقيل خارج خيط الواجهة حين تدعم المنصّة العزل (`Isolate`).
library;

export 'off_ui_io.dart' if (dart.library.js_interop) 'off_ui_web.dart';
