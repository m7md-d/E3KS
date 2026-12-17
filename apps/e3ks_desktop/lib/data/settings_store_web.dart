/// تفضيلات المستخدم على الويب — محفوظة محليًا في `localStorage` بلا خادم.
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:material_ui/material_ui.dart';

const String _storageKey = 'e3ks.settings.v1';

class SettingsStore extends ChangeNotifier {
  SettingsStore(this._locale);

  Locale _locale;

  Locale get locale => _locale;

  /// المتصفّح لا يتيح اختيار مجلد خطوط على القرص.
  String? get fontFolder => null;

  static const List<Locale> supported = [Locale('ar'), Locale('en')];

  static Future<SettingsStore> open() async {
    var locale = _systemDefault();
    final raw = _readStorage(_storageKey);
    if (raw != null) {
      try {
        final data = jsonDecode(raw);
        final code = data is Map ? data['locale'] as String? : null;
        if (code != null && supported.any((l) => l.languageCode == code)) {
          locale = Locale(code);
        }
      } on Object {
        // قيمة تالفة لا تمنع التشغيل.
      }
    }
    return SettingsStore(locale);
  }

  static Locale _systemDefault() {
    final navigator = globalContext.getProperty<JSAny?>('navigator'.toJS);
    final lang = navigator.isA<JSObject>()
        ? (navigator as JSObject).getProperty<JSAny?>('language'.toJS)
        : null;
    final raw = lang.isA<JSString>() ? (lang as JSString).toDart : '';
    final code = raw.split(RegExp('[_-]')).first.toLowerCase();
    return supported.any((l) => l.languageCode == code)
        ? Locale(code)
        : const Locale('ar');
  }

  Future<void> setLocale(Locale value) async {
    if (value == _locale) return;
    _locale = value;
    notifyListeners();
    _writeStorage(_storageKey, jsonEncode({'locale': _locale.languageCode}));
  }

  Future<void> setFontFolder(String? path) async {}
}

JSObject? get _localStorage {
  final storage = globalContext.getProperty<JSAny?>('localStorage'.toJS);
  return storage.isA<JSObject>() ? storage as JSObject : null;
}

String? _readStorage(String key) {
  try {
    final value = _localStorage?.callMethod<JSAny?>('getItem'.toJS, key.toJS);
    return value.isA<JSString>() ? (value as JSString).toDart : null;
  } on Object {
    return null;
  }
}

void _writeStorage(String key, String value) {
  try {
    _localStorage?.callMethod<JSAny?>('setItem'.toJS, key.toJS, value.toJS);
  } on Object {
    // وضع التصفّح الخاصّ قد يرفض الكتابة في `localStorage`؛ نواصل في الذاكرة.
  }
}
