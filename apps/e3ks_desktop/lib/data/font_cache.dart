/// مخزن الخطوط: على القرص في سطح المكتب، وفي الذاكرة على الويب.
library;

export 'font_cache_io.dart' if (dart.library.js_interop) 'font_cache_web.dart';
