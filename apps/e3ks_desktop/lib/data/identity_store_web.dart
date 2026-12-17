/// تخزين الهويات في المتصفّح عبر `localStorage` بلا خادم.
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';

import 'identity.dart';

const String _storageKey = 'e3ks.identities.v1';

class IdentityStore extends ChangeNotifier {
  IdentityStore();

  final List<Identity> _items = [];

  List<Identity> get items => List.unmodifiable(_items);

  static Future<IdentityStore> open() async {
    final store = IdentityStore();
    await store.reload();
    return store;
  }

  Future<void> reload() async {
    _items.clear();
    final raw = _readStorage(_storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final entry in decoded) {
            final identity = Identity.fromJson(entry);
            if (identity != null) _items.add(identity);
          }
        }
      } on Object {
        // قيمة تالفة لا تمنع التشغيل.
      }
    }
    _items.sort((a, b) => a.name.compareTo(b.name));
    notifyListeners();
  }

  Future<void> save(Identity identity) async {
    _items.removeWhere((item) => item.name == identity.name);
    _items.add(identity);
    _items.sort((a, b) => a.name.compareTo(b.name));
    _persist();
    notifyListeners();
  }

  Future<void> delete(Identity identity) async {
    _items.removeWhere((item) => item.name == identity.name);
    _persist();
    notifyListeners();
  }

  void _persist() {
    _writeStorage(
      _storageKey,
      jsonEncode([for (final item in _items) item.toJson()]),
    );
  }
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
    // وضع التصفّح الخاصّ قد يرفض الكتابة؛ نواصل في الذاكرة.
  }
}
