/// مجلد خطوط المستخدم: متاح على سطح المكتب، غير متاح على الويب.
library;

export 'folder_fonts_io.dart'
    if (dart.library.js_interop) 'folder_fonts_web.dart';
