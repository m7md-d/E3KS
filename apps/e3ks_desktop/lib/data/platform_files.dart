/// عمليات نظام الملفات المعلَنة للمنصّة (سطح المكتب مقابل الويب).
library;

export 'platform_files_io.dart'
    if (dart.library.js_interop) 'platform_files_web.dart';
