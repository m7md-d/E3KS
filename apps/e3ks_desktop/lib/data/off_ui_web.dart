/// تشغيل غير متزامن على الويب (لا `dart:isolate` في المتصفّح).
library;

import 'dart:async';

Future<T> runOffUi<T>(FutureOr<T> Function() work) async {
  await Future<void>.value();
  return await work();
}
