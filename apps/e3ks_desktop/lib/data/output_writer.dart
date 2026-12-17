/// كتابة المخرَج: ذرّيًّا على القرص في سطح المكتب، وتنزيلًا في المتصفّح.
library;

export 'output_writer_io.dart'
    if (dart.library.js_interop) 'output_writer_web.dart';
