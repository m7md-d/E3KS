/// تنزيل المخرَج في المتصفّح عبر `Blob` ورابط `<a download>` بلا خادم.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

Future<void> writeOutput(String path, Uint8List bytes) async {
  final blobCtor = globalContext.getProperty<JSFunction>('Blob'.toJS);
  final parts = <JSAny>[bytes.toJS].toJS;
  final options = JSObject()
    ..setProperty('type'.toJS, 'application/octet-stream'.toJS);
  final blob = blobCtor.callAsConstructor<JSObject>(parts, options);

  final urlApi = globalContext.getProperty<JSObject>('URL'.toJS);
  final objectUrl = urlApi.callMethod<JSString>('createObjectURL'.toJS, blob);

  final document = globalContext.getProperty<JSObject>('document'.toJS);
  final anchor = document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  anchor
    ..setProperty('href'.toJS, objectUrl)
    ..setProperty('download'.toJS, path.toJS);
  anchor.callMethod<JSAny?>('click'.toJS);
  urlApi.callMethod<JSAny?>('revokeObjectURL'.toJS, objectUrl);
}
