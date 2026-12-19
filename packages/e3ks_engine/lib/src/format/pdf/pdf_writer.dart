/// كاتب التحديث التزايدي لملفات PDF (ISO 32000-1 §7.5.6).
///
/// **الأمانة البايتية للـPDF:** بايتات الملف الأصلي تخرج كما دخلت بايتًا
/// ببايت، ويُلحَق في ذيل الملف فقط الكائنات التي تغيّرت ألوانها مع جدول
/// `xref` تزايدي يطابق نوع المصدر (جدول تقليدي أو `XRef Stream`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'pdf_parser.dart';

/// يُنتج ملف PDF محدَّثًا تزايديًا بكائنات التدفّق المعدَّلة [modifiedStreams].
///
/// إذا كانت [modifiedStreams] فارغة، تُرجَع بايتات المصدر بذاتها دون أي تغيير.
Uint8List writePdfIncrementalUpdate(
  PdfDocument doc,
  Map<int, Uint8List> modifiedStreams,
) {
  if (modifiedStreams.isEmpty) return doc.bytes;

  final out = BytesBuilder(copy: false);
  out.add(doc.bytes);
  // نفصل التحديث التزايدي بسطر جديد إن لم ينتهِ المصدر به.
  if (doc.bytes.isNotEmpty &&
      doc.bytes.last != 0x0A &&
      doc.bytes.last != 0x0D) {
    out.addByte(0x0A);
  }

  final offsets = <int, int>{};
  final sortedIds = modifiedStreams.keys.toList()..sort();

  for (final objNum in sortedIds) {
    final original = doc.objects[objNum];
    if (original == null) continue;
    final uncompressed = modifiedStreams[objNum]!;
    final compressed = Uint8List.fromList(ZLibEncoder().encode(uncompressed));
    final newDict = _rewriteStreamDict(original.dictText, compressed.length);

    offsets[objNum] = out.length;
    out.add(latin1.encode('$objNum ${original.genNum} obj\n'));
    out.add(latin1.encode('<< $newDict >>\nstream\n'));
    out.add(compressed);
    out.add(latin1.encode('\nendstream\nendobj\n'));
  }

  if (doc.usesXrefStream) {
    _appendXrefStream(out, doc, offsets);
  } else {
    _appendClassicXref(out, doc, offsets);
  }

  return out.takeBytes();
}

void _appendClassicXref(
  BytesBuilder out,
  PdfDocument doc,
  Map<int, int> offsets,
) {
  final xrefOffset = out.length;
  final sorted = offsets.keys.toList()..sort();

  out.add(latin1.encode('xref\n'));
  for (final objNum in sorted) {
    final gen = doc.objects[objNum]?.genNum ?? 0;
    final off = offsets[objNum]!.toString().padLeft(10, '0');
    final g = gen.toString().padLeft(5, '0');
    out.add(latin1.encode('$objNum 1\n'));
    out.add(latin1.encode('$off $g n \n'));
  }

  final trailer = StringBuffer()
    ..write('trailer\n<< /Size ${doc.size} /Root ${doc.rootRef}')
    ..write(doc.infoRef != null ? ' /Info ${doc.infoRef}' : '')
    ..write(doc.idArray != null ? ' /ID ${doc.idArray}' : '')
    ..write(' /Prev ${doc.startXref} >>\n')
    ..write('startxref\n$xrefOffset\n%%EOF\n');

  out.add(latin1.encode(trailer.toString()));
}

void _appendXrefStream(
  BytesBuilder out,
  PdfDocument doc,
  Map<int, int> offsets,
) {
  final xrefObjNum = doc.size;
  final newSize = xrefObjNum + 1;
  final xrefOffset = out.length;

  final allOffsets = <int, int>{...offsets, xrefObjNum: xrefOffset};
  final sorted = allOffsets.keys.toList()..sort();

  // كل مدخلة 7 بايتات: /W [1 4 2] (النوع 1 بايت، الإزاحة 4 بايتات، الجيل 2 بايت).
  final indexBuf = StringBuffer();
  final rawEntries = BytesBuilder(copy: false);

  for (final objNum in sorted) {
    final offset = allOffsets[objNum]!;
    final gen = doc.objects[objNum]?.genNum ?? 0;
    if (indexBuf.isNotEmpty) indexBuf.write(' ');
    indexBuf.write('$objNum 1');
    rawEntries.add(_encodeXrefRow(1, offset, gen));
  }

  final compressedXref = Uint8List.fromList(
    ZLibEncoder().encode(rawEntries.takeBytes()),
  );

  final dict = StringBuffer()
    ..write('/Type /XRef /Size $newSize /Root ${doc.rootRef}')
    ..write(doc.infoRef != null ? ' /Info ${doc.infoRef}' : '')
    ..write(doc.idArray != null ? ' /ID ${doc.idArray}' : '')
    ..write(' /Prev ${doc.startXref}')
    ..write(' /W [1 4 2]')
    ..write(' /Index [$indexBuf]')
    ..write(' /Filter /FlateDecode')
    ..write(' /Length ${compressedXref.length}');

  out.add(latin1.encode('$xrefObjNum 0 obj\n<< $dict >>\nstream\n'));
  out.add(compressedXref);
  out.add(latin1.encode('\nendstream\nendobj\n'));
  out.add(latin1.encode('startxref\n$xrefOffset\n%%EOF\n'));
}

Uint8List _encodeXrefRow(int type, int offset, int gen) {
  final row = Uint8List(7);
  row[0] = type & 0xFF;
  row[1] = (offset >> 24) & 0xFF;
  row[2] = (offset >> 16) & 0xFF;
  row[3] = (offset >> 8) & 0xFF;
  row[4] = offset & 0xFF;
  row[5] = (gen >> 8) & 0xFF;
  row[6] = gen & 0xFF;
  return row;
}

/// يحذف `/Length` و`/Filter` و`/DecodeParms` القديمة من قاموس التدفّق
/// ويبقي سائر المفاتيح (مثل `/Resources` و`/BBox` في `Form XObject`) سليمة.
String _rewriteStreamDict(String oldDict, int newLength) {
  var cleaned = _removeDictEntry(oldDict, 'Length');
  cleaned = _removeDictEntry(cleaned, 'Filter');
  cleaned = _removeDictEntry(cleaned, 'DecodeParms');
  cleaned = cleaned.trim();
  if (cleaned.isEmpty) {
    return '/Filter /FlateDecode /Length $newLength';
  }
  return '$cleaned /Filter /FlateDecode /Length $newLength';
}

String _removeDictEntry(String dict, String key) {
  final pattern = RegExp('/$key(?=[\\s/<\\[\\(])');
  var result = dict;
  while (true) {
    final m = pattern.firstMatch(result);
    if (m == null) break;
    var pos = m.end;
    while (pos < result.length && _isWsChar(result.codeUnitAt(pos))) {
      pos++;
    }
    final valueEnd = _skipPdfValue(result, pos);
    result = '${result.substring(0, m.start)} ${result.substring(valueEnd)}';
  }
  return result;
}

bool _isWsChar(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

int _skipPdfValue(String s, int start) {
  if (start >= s.length) return s.length;
  final c = s.codeUnitAt(start);
  if (c == 0x3C && start + 1 < s.length && s.codeUnitAt(start + 1) == 0x3C) {
    var depth = 0;
    var i = start;
    while (i + 1 < s.length) {
      if (s.codeUnitAt(i) == 0x3C && s.codeUnitAt(i + 1) == 0x3C) {
        depth++;
        i += 2;
      } else if (s.codeUnitAt(i) == 0x3E && s.codeUnitAt(i + 1) == 0x3E) {
        depth--;
        i += 2;
        if (depth == 0) return i;
      } else {
        i++;
      }
    }
    return s.length;
  }
  if (c == 0x5B) {
    var depth = 0;
    for (var i = start; i < s.length; i++) {
      if (s[i] == '[') depth++;
      if (s[i] == ']') {
        depth--;
        if (depth == 0) return i + 1;
      }
    }
    return s.length;
  }
  // مرجع غير مباشر مثل `12 0 R`
  final refMatch = RegExp(r'^\d+\s+\d+\s+R').firstMatch(s.substring(start));
  if (refMatch != null) return start + refMatch.end;

  // رمز مفرد (اسم `/FlateDecode` أو رقم `123`)
  var i = start;
  if (s[i] == '/') i++;
  while (i < s.length &&
      !_isWsChar(s.codeUnitAt(i)) &&
      s[i] != '/' &&
      s[i] != '[' &&
      s[i] != '<' &&
      s[i] != '>') {
    i++;
  }
  return i;
}
