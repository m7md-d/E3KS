/// مخزن الخطوط في الذاكرة على الويب (الجلسة الحالية).
library;

import 'dart:typed_data';

final class CachedFont {
  const CachedFont({
    required this.family,
    required this.bytes,
    required this.fetchedAt,
  });

  final String family;
  final int bytes;
  final DateTime fetchedAt;
}

final class FontCache {
  FontCache();

  final Map<String, ({Uint8List data, DateTime addedAt})> _store = {};

  static Future<FontCache> open() async => FontCache();

  bool has(String family) => _store.containsKey(family.trim());

  Uint8List? read(String family) => _store[family.trim()]?.data;

  Future<void> write(String family, List<int> bytes) async {
    _store[family.trim()] = (
      data: Uint8List.fromList(bytes),
      addedAt: DateTime.now(),
    );
  }

  List<CachedFont> list() {
    final items = [
      for (final entry in _store.entries)
        CachedFont(
          family: entry.key,
          bytes: entry.value.data.length,
          fetchedAt: entry.value.addedAt,
        ),
    ];
    items.sort((a, b) => b.bytes.compareTo(a.bytes));
    return items;
  }

  int get totalBytes => list().fold(0, (sum, f) => sum + f.bytes);

  void delete(CachedFont font) => _store.remove(font.family);

  void clear() => _store.clear();
}
