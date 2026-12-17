/// تشغيل عمل ثقيل في `Isolate` منفصل على سطح المكتب.
library;

import 'dart:async';
import 'dart:isolate';

Future<T> runOffUi<T>(FutureOr<T> Function() work) => Isolate.run(work);
