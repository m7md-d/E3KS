/// تخزين الهويات: ملفات JSON على سطح المكتب، و`localStorage` على الويب.
library;

export 'identity_store_io.dart'
    if (dart.library.js_interop) 'identity_store_web.dart';
