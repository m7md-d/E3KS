/// تفضيلات المستخدم: على القرص في سطح المكتب، وفي `localStorage` على الويب.
library;

export 'settings_store_io.dart'
    if (dart.library.js_interop) 'settings_store_web.dart';
