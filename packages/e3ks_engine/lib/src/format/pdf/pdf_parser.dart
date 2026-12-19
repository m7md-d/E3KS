/// محلّل PDF خالص بـDart: يقرأ البنية الثنائية وجداول `xref` وتدفّقات
/// XRef و`ObjStm` وشجرة الصفحات و`Form XObjects` دون اعتماديات أصلية.
///
/// يلتزم بقاعدة الرفض الصريح (`00` §١/١):
/// - `/Encrypt` يُرفَض بـ[IssueCode.encryptedPdf].
/// - التوقيع الرقمي (`/Type /Sig` مع `/ByteRange`) يُرفَض بـ[IssueCode.signedPdf].
/// - البنية التالفة تُرفَض بـ[IssueCode.malformedPdf].
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../diagnostics/engine_issue.dart';
import '../../diagnostics/engine_result.dart';

/// هل تبدأ البايتات بترويسة PDF صالحة (`%PDF-` ضمن أوّل ١٠٢٤ بايت وفق ISO 32000)؟
///
/// أرشيفات ZIP (`PK\x03\x04` وغيرها) تُستبعد فورًا كي لا يُخطئ أرشيف OOXML
/// يحمل اسم ملف يضم `%PDF-` في أول كيلوبايت.
bool isPdfBytes(Uint8List bytes) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07)) {
    return false;
  }
  final limit = bytes.length < 1024 ? bytes.length : 1024;
  for (var i = 0; i <= limit - 5; i++) {
    if (bytes[i] == 0x25 && // %
        bytes[i + 1] == 0x50 && // P
        bytes[i + 2] == 0x44 && // D
        bytes[i + 3] == 0x46 && // F
        bytes[i + 4] == 0x2D) {
      return true;
    }
  }
  return false;
}

/// كائن PDF غير مباشر (بقاموسه وتدفّقه الثنائي إن وُجد).
final class PdfObject {
  const PdfObject({
    required this.objNum,
    required this.genNum,
    required this.dictText,
    required this.bodyText,
    this.streamBytes,
  });

  final int objNum;
  final int genNum;

  /// نص القاموس الداخلي (`<< ... >>`) بصيغة Latin-1، أو فارغ إن لم يكن قاموسًا.
  final String dictText;

  /// نص الكائن غير التدفّقي كاملًا (بصيغة Latin-1).
  final String bodyText;

  /// بايتات التدفّق الخام بين `stream` و`endstream` إن كان كائن تدفّق.
  final Uint8List? streamBytes;

  bool get isStream => streamBytes != null;
}

/// جدول فكّ رموز الخط (`/ToUnicode` CMap) من رموز المحارف إلى Unicode.
final class PdfToUnicodeMap {
  const PdfToUnicodeMap({required this.oneByte, required this.twoByte});

  final Map<int, String> oneByte;
  final Map<int, String> twoByte;

  bool get isEmpty => oneByte.isEmpty && twoByte.isEmpty;

  /// يفكّ بايتات سلسلة PDF (عبر رموز ٢-بايت أولًا ثم ١-بايت) إلى نص Unicode.
  String decode(Uint8List bytes) {
    final out = StringBuffer();
    var i = 0;
    while (i < bytes.length) {
      if (twoByte.isNotEmpty && i + 1 < bytes.length) {
        final code2 = (bytes[i] << 8) | bytes[i + 1];
        final mapped2 = twoByte[code2];
        if (mapped2 != null) {
          out.write(mapped2);
          i += 2;
          continue;
        }
      }
      if (oneByte.isNotEmpty) {
        final mapped1 = oneByte[bytes[i]];
        if (mapped1 != null) {
          out.write(mapped1);
          i++;
          continue;
        }
      }
      if (twoByte.isNotEmpty && oneByte.isEmpty && i + 1 < bytes.length) {
        i += 2;
      } else {
        i++;
      }
    }
    return out.toString();
  }
}

/// صفحة واحدة مستخرَجة من شجرة `/Pages`.
final class PdfPageInfo {
  const PdfPageInfo({
    required this.pageNumber,
    required this.objNum,
    required this.widthPt,
    required this.heightPt,
    this.originXPt = 0,
    this.originYPt = 0,
    required this.contentStreamIds,
    required this.xObjectIds,
    this.xObjectByName = const {},
    this.xObjectMatrices = const {},
    required this.colorSpaceComponents,
    this.fontToUnicode = const {},
  });

  final int pageNumber;
  final int objNum;
  final double widthPt;
  final double heightPt;
  final double originXPt;
  final double originYPt;
  final List<int> contentStreamIds;

  /// تدفّقات `Form XObject` القابلة للوصول من هذه الصفحة.
  final List<int> xObjectIds;

  /// خريطة اسم الـForm XObject (مثل `Fm1`) إلى رقم كائنه لاستدعائه في موضعه عند `Do`.
  final Map<String, int> xObjectByName;

  /// مصفوفة `/Matrix` إن صرّح بها `Form XObject` (٦ أرقام).
  final Map<int, List<double>> xObjectMatrices;

  /// عدد مكوّنات فضاءات اللون المسمّاة في موارد الصفحة (مثل `/CS1 -> 3`).
  final Map<String, int> colorSpaceComponents;

  /// جداول `/ToUnicode` للخطوط المعرَّفة في موارد الصفحة (مثل `F1 -> CMap`).
  final Map<String, PdfToUnicodeMap> fontToUnicode;
}

/// مستند PDF مفتوح وجاهز للفحص والتحويل والمعاينة.
final class PdfDocument {
  PdfDocument._({
    required this.bytes,
    required this.startXref,
    required this.usesXrefStream,
    required this.size,
    required this.rootRef,
    required this.infoRef,
    required this.idArray,
    required this.objects,
    required this.pages,
  });

  final Uint8List bytes;
  final int startXref;
  final bool usesXrefStream;
  final int size;
  final String rootRef;
  final String? infoRef;
  final String? idArray;
  final Map<int, PdfObject> objects;
  final List<PdfPageInfo> pages;

  /// يفتح مستند PDF ويُخضعه لفحوص السلامة (التشفير، التوقيع، البنية، الصفحات).
  static EngineResult<PdfDocument> open(Uint8List bytes) {
    if (!isPdfBytes(bytes)) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'missing %PDF- header',
        ),
      ]);
    }

    final latin = latin1.decode(bytes);
    final startXref = _findLastStartXref(latin);
    if (startXref == null || startXref < 0 || startXref >= bytes.length) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'missing or invalid startxref offset',
        ),
      ]);
    }

    // ١ — قراءة سلسلة xref (التقليدية أو XRef Stream) وجمع مواضع الكائنات.
    final xrefEntries = <int, _XrefEntry>{};
    var usesXrefStream = false;
    var maxSize = 0;
    String? rootRef;
    String? infoRef;
    String? idArray;
    var encrypted = false;

    final visitedXrefs = <int>{};
    int? cursor = startXref;
    var isFirstXref = true;

    while (cursor != null && !visitedXrefs.contains(cursor)) {
      visitedXrefs.add(cursor);
      final parsed = _parseXrefAt(bytes, latin, cursor);
      if (parsed == null) {
        if (isFirstXref) {
          return const Failed([
            EngineIssue(
              code: IssueCode.malformedPdf,
              detail: 'unable to parse xref section at startxref',
            ),
          ]);
        }
        break;
      }
      if (isFirstXref) {
        usesXrefStream = parsed.isStream;
        isFirstXref = false;
      }
      if (parsed.size > maxSize) maxSize = parsed.size;
      rootRef ??= parsed.rootRef;
      infoRef ??= parsed.infoRef;
      idArray ??= parsed.idArray;
      if (parsed.hasEncrypt) encrypted = true;

      for (final e in parsed.entries.entries) {
        // الأحدث (الأول في السلسلة) يغلب على الأقدم.
        xrefEntries.putIfAbsent(e.key, () => e.value);
      }

      // PDF هجين (ISO 32000-1 §7.5.8.4): جدول xref تقليدي يشير إلى /XRefStm.
      final hybridOff = parsed.xrefStm;
      if (hybridOff != null &&
          hybridOff >= 0 &&
          hybridOff < bytes.length &&
          !visitedXrefs.contains(hybridOff)) {
        visitedXrefs.add(hybridOff);
        final hybrid = _parseXrefAt(bytes, latin, hybridOff);
        if (hybrid != null) {
          if (hybrid.size > maxSize) maxSize = hybrid.size;
          rootRef ??= hybrid.rootRef;
          infoRef ??= hybrid.infoRef;
          idArray ??= hybrid.idArray;
          if (hybrid.hasEncrypt) encrypted = true;
          for (final e in hybrid.entries.entries) {
            xrefEntries.putIfAbsent(e.key, () => e.value);
          }
        }
      }

      cursor = parsed.prev;
    }

    if (encrypted) {
      return const Failed([
        EngineIssue(
          code: IssueCode.encryptedPdf,
          detail: 'PDF contains /Encrypt dictionary',
        ),
      ]);
    }

    // ٢ — قراءة الكائنات غير المضغوطة أولًا، ثم فك ضغط ObjStm.
    final objects = <int, PdfObject>{};
    for (final entry in xrefEntries.entries) {
      final info = entry.value;
      if (info.type == 1 && info.field2 >= 0 && info.field2 < bytes.length) {
        final obj = _parseIndirectObjectAt(bytes, latin, info.field2);
        if (obj != null) objects[obj.objNum] = obj;
      }
    }

    // احتياط: مسح الكائنات المباشرة إن كانت بعض مواضع xref غير قياسية.
    if (objects.isEmpty) {
      _scanDirectObjects(bytes, latin, objects);
    }

    // فك ضغط Object Streams (`/Type /ObjStm`) لاستخراج القواميس المضغوطة.
    final objStmGroups = <int, List<int>>{};
    for (final entry in xrefEntries.entries) {
      if (entry.value.type == 2) {
        objStmGroups.putIfAbsent(entry.value.field2, () => []).add(entry.key);
      }
    }
    for (final stmEntry in objStmGroups.entries) {
      final stmId = stmEntry.key;
      final allowed = stmEntry.value.toSet();
      final stmObj = objects[stmId];
      if (stmObj == null || !stmObj.isStream) continue;
      final decoded = inflatePdfStream(stmObj);
      if (decoded == null) continue;
      _unpackObjStm(stmObj.dictText, decoded, objects, allowed);
    }

    // فحص التشفير والتوقيع الرقمي داخل الكائنات بعد فك ObjStm أيضًا.
    for (final obj in objects.values) {
      if (_hasDictKey(obj.dictText, 'Encrypt')) {
        return const Failed([
          EngineIssue(
            code: IssueCode.encryptedPdf,
            detail: 'PDF object contains /Encrypt',
          ),
        ]);
      }
      if (_isSignatureObject(obj.dictText)) {
        return const Failed([
          EngineIssue(
            code: IssueCode.signedPdf,
            detail: 'PDF contains digital signature (/ByteRange)',
          ),
        ]);
      }
    }

    if (rootRef == null) {
      for (final obj in objects.values) {
        if (_dictNameValue(obj.dictText, 'Type') == 'Catalog') {
          rootRef = '${obj.objNum} ${obj.genNum} R';
          break;
        }
      }
    }
    if (rootRef == null) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'missing /Root catalog reference',
        ),
      ]);
    }

    final rootId = _refObjNum(rootRef);
    final rootObj = rootId == null ? null : objects[rootId];
    if (rootObj == null) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'unable to resolve /Root catalog object',
        ),
      ]);
    }

    final pagesRef = _dictRefValue(rootObj.dictText, 'Pages');
    final pagesId = pagesRef == null ? null : _refObjNum(pagesRef);
    if (pagesId == null || !objects.containsKey(pagesId)) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'missing /Pages tree root',
        ),
      ]);
    }

    final pages = <PdfPageInfo>[];
    _collectPages(
      objects: objects,
      nodeId: pagesId,
      inheritedBox: const [0, 0, 595.3, 841.9],
      inheritedResources: '',
      inheritedRotate: 0,
      visited: <int>{},
      out: pages,
    );

    if (pages.isEmpty) {
      return const Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail: 'no readable /Page nodes found',
        ),
      ]);
    }

    var effectiveSize = maxSize;
    for (final id in objects.keys) {
      if (id >= effectiveSize) effectiveSize = id + 1;
    }

    return Ok(
      PdfDocument._(
        bytes: bytes,
        startXref: startXref,
        usesXrefStream: usesXrefStream,
        size: effectiveSize,
        rootRef: rootRef,
        infoRef: infoRef,
        idArray: idArray,
        objects: objects,
        pages: pages,
      ),
    );
  }

  /// يفك ضغط تدفّق كائن إن كان بلا مرشّح أو بـ`FlateDecode` وحده.
  Uint8List? decodeStream(int objNum) {
    final obj = objects[objNum];
    if (obj == null || !obj.isStream) return null;
    return inflatePdfStream(obj);
  }
}

/// يفكّ ضغط تدفّق PDF (بلا مرشّح أو `FlateDecode` مع دعم متنبّئ PNG/TIFF).
Uint8List? inflatePdfStream(PdfObject obj) {
  final raw = obj.streamBytes;
  if (raw == null) return null;

  final filters = _parseFilters(obj.dictText);
  if (filters.isEmpty) return raw;
  if (filters.length != 1 || filters.first != 'FlateDecode') return null;

  Uint8List inflated;
  try {
    inflated = Uint8List.fromList(ZLibDecoder().decodeBytes(raw));
  } on Object {
    // بعض مولّدات PDF تترك بايتات حشو زائدة في نهاية التدفّق؛ نحاول بدون آخر بايتين.
    if (raw.length <= 2) return null;
    try {
      inflated = Uint8List.fromList(
        ZLibDecoder().decodeBytes(raw.sublist(0, raw.length - 1)),
      );
    } on Object {
      return null;
    }
  }

  final decodeParms = _extractSubDict(obj.dictText, 'DecodeParms');
  if (decodeParms == null) return inflated;
  final predictor = _dictIntValue(decodeParms, 'Predictor') ?? 1;
  if (predictor <= 1) return inflated;

  final columns = _dictIntValue(decodeParms, 'Columns') ?? 1;
  final colors = _dictIntValue(decodeParms, 'Colors') ?? 1;
  final bitsPerComponent = _dictIntValue(decodeParms, 'BitsPerComponent') ?? 8;
  if (bitsPerComponent != 8 ||
      columns <= 0 ||
      columns > 1000000 ||
      colors <= 0 ||
      colors > 16) {
    return null;
  }
  final bpp = colors;
  final rowBytes = columns * bpp;

  if (predictor >= 10 && predictor <= 15) {
    return _decodePngPredictor(inflated, rowBytes, bpp);
  }
  return null;
}

Uint8List? _decodePngPredictor(Uint8List data, int rowBytes, int bpp) {
  final stride = rowBytes + 1;
  if (stride <= 1 || data.length % stride != 0) return null;
  final rows = data.length ~/ stride;
  final out = Uint8List(rows * rowBytes);
  final prev = Uint8List(rowBytes);

  for (var r = 0; r < rows; r++) {
    final filter = data[r * stride];
    final srcBase = r * stride + 1;
    final dstBase = r * rowBytes;
    for (var i = 0; i < rowBytes; i++) {
      final x = data[srcBase + i];
      final a = i >= bpp ? out[dstBase + i - bpp] : 0;
      final b = prev[i];
      final c = i >= bpp ? prev[i - bpp] : 0;
      final v = switch (filter) {
        0 => x,
        1 => (x + a) & 0xFF,
        2 => (x + b) & 0xFF,
        3 => (x + ((a + b) >> 1)) & 0xFF,
        4 => (x + _paeth(a, b, c)) & 0xFF,
        _ => x,
      };
      out[dstBase + i] = v;
    }
    prev.setRange(0, rowBytes, out, dstBase);
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

final class _XrefEntry {
  const _XrefEntry(this.type, this.field2, this.field3);
  final int type; // 0=free, 1=uncompressed offset, 2=in ObjStm
  final int field2;
  final int field3;
}

final class _ParsedXref {
  const _ParsedXref({
    required this.isStream,
    required this.size,
    required this.entries,
    this.rootRef,
    this.infoRef,
    this.idArray,
    this.prev,
    this.xrefStm,
    this.hasEncrypt = false,
  });

  final bool isStream;
  final int size;
  final Map<int, _XrefEntry> entries;
  final String? rootRef;
  final String? infoRef;
  final String? idArray;
  final int? prev;
  final int? xrefStm;
  final bool hasEncrypt;
}

int? _findLastStartXref(String latin) {
  final idx = latin.lastIndexOf('startxref');
  if (idx < 0) return null;
  final after = latin.substring(idx + 9);
  final match = RegExp(r'^\s*(\d+)').firstMatch(after);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

_ParsedXref? _parseXrefAt(Uint8List bytes, String latin, int offset) {
  var pos = offset;
  while (pos < bytes.length && _isWs(bytes[pos])) {
    pos++;
  }
  if (pos >= bytes.length) return null;

  // جدول xref تقليدي
  if (pos + 4 <= bytes.length && latin.startsWith('xref', pos)) {
    return _parseClassicXref(latin, pos + 4);
  }

  // تدفّق XRef Stream (PDF 1.5+)
  final obj = _parseIndirectObjectAt(bytes, latin, pos);
  if (obj == null || !obj.isStream) return null;
  if (_dictNameValue(obj.dictText, 'Type') != 'XRef') return null;

  final decoded = inflatePdfStream(obj);
  if (decoded == null) return null;

  final w = _dictIntArray(obj.dictText, 'W');
  if (w == null || w.length != 3) return null;
  if (w.any((v) => v < 0 || v > 8)) return null;
  final size = _dictIntValue(obj.dictText, 'Size') ?? 0;
  final index = _dictIntArray(obj.dictText, 'Index') ?? [0, size];
  final entryLen = w[0] + w[1] + w[2];
  if (entryLen <= 0) return null;

  final entries = <int, _XrefEntry>{};
  var cursor = 0;
  for (var s = 0; s + 1 < index.length; s += 2) {
    final startObj = index[s];
    final count = index[s + 1];
    if (startObj < 0 || count < 0) continue;
    for (var i = 0; i < count; i++) {
      if (cursor + entryLen > decoded.length) break;
      final f1 = w[0] == 0 ? 1 : _readBigEndian(decoded, cursor, w[0]);
      final f2 = _readBigEndian(decoded, cursor + w[0], w[1]);
      final f3 = _readBigEndian(decoded, cursor + w[0] + w[1], w[2]);
      entries[startObj + i] = _XrefEntry(f1, f2, f3);
      cursor += entryLen;
    }
  }

  return _ParsedXref(
    isStream: true,
    size: size,
    entries: entries,
    rootRef: _dictRefValue(obj.dictText, 'Root'),
    infoRef: _dictRefValue(obj.dictText, 'Info'),
    idArray: _dictArrayRaw(obj.dictText, 'ID'),
    prev: _dictIntValue(obj.dictText, 'Prev'),
    hasEncrypt: _hasDictKey(obj.dictText, 'Encrypt'),
  );
}

_ParsedXref? _parseClassicXref(String latin, int start) {
  final trailerPos = latin.indexOf('trailer', start);
  if (trailerPos < 0) return null;

  final tableText = latin.substring(start, trailerPos);
  final entries = <int, _XrefEntry>{};
  final lines = tableText.split(RegExp(r'\r\n|\r|\n'));

  var curObj = 0;
  var remaining = 0;
  final headerRe = RegExp(r'^\s*(\d+)\s+(\d+)\s*$');
  final entryRe = RegExp(r'^\s*(\d{10})\s+(\d{5})\s+([fn])\s*$');

  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    if (remaining == 0) {
      final m = headerRe.firstMatch(line);
      if (m != null) {
        curObj = int.parse(m.group(1)!);
        remaining = int.parse(m.group(2)!);
      }
    } else {
      final m = entryRe.firstMatch(line);
      if (m != null) {
        final offset = int.parse(m.group(1)!);
        final gen = int.parse(m.group(2)!);
        final used = m.group(3) == 'n';
        entries[curObj] = _XrefEntry(used ? 1 : 0, offset, gen);
        curObj++;
        remaining--;
      }
    }
  }

  final dictStart = latin.indexOf('<<', trailerPos);
  if (dictStart < 0) return null;
  final dictEnd = _findMatchingDictEnd(latin, dictStart);
  if (dictEnd < 0) return null;
  final dictText = latin.substring(dictStart + 2, dictEnd);

  return _ParsedXref(
    isStream: false,
    size: _dictIntValue(dictText, 'Size') ?? 0,
    entries: entries,
    rootRef: _dictRefValue(dictText, 'Root'),
    infoRef: _dictRefValue(dictText, 'Info'),
    idArray: _dictArrayRaw(dictText, 'ID'),
    prev: _dictIntValue(dictText, 'Prev'),
    xrefStm: _dictIntValue(dictText, 'XRefStm'),
    hasEncrypt: _hasDictKey(dictText, 'Encrypt'),
  );
}

int _readBigEndian(Uint8List bytes, int offset, int width) {
  var v = 0;
  for (var i = 0; i < width; i++) {
    v = (v << 8) | bytes[offset + i];
  }
  return v;
}

PdfObject? _parseIndirectObjectAt(Uint8List bytes, String latin, int offset) {
  final headEnd = offset + 64 < latin.length ? offset + 64 : latin.length;
  final headMatch = RegExp(
    r'^\s*(\d+)\s+(\d+)\s+obj\b',
  ).firstMatch(latin.substring(offset, headEnd));
  if (headMatch == null) return null;

  final objNum = int.parse(headMatch.group(1)!);
  final genNum = int.parse(headMatch.group(2)!);
  var pos = offset + headMatch.end;
  while (pos < bytes.length && _isWs(bytes[pos])) {
    pos++;
  }

  String dictText = '';
  int afterDict = pos;
  if (pos + 2 <= latin.length && latin.startsWith('<<', pos)) {
    final dictEnd = _findMatchingDictEnd(latin, pos);
    if (dictEnd < 0) return null;
    dictText = latin.substring(pos + 2, dictEnd);
    afterDict = dictEnd + 2;
  }

  var check = afterDict;
  while (check < bytes.length && _isWs(bytes[check])) {
    check++;
  }

  if (check + 6 <= latin.length && latin.startsWith('stream', check)) {
    var dataStart = check + 6;
    while (dataStart < bytes.length &&
        (bytes[dataStart] == 0x20 || bytes[dataStart] == 0x09)) {
      dataStart++;
    }
    if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
    if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;

    final declaredLen = _dictIntValue(dictText, 'Length');
    int dataEnd = -1;
    if (declaredLen != null &&
        declaredLen >= 0 &&
        dataStart + declaredLen <= bytes.length) {
      var probe = dataStart + declaredLen;
      while (probe < bytes.length &&
          (bytes[probe] == 0x0D ||
              bytes[probe] == 0x0A ||
              bytes[probe] == 0x20)) {
        probe++;
      }
      if (probe + 9 <= latin.length && latin.startsWith('endstream', probe)) {
        dataEnd = dataStart + declaredLen;
      }
    }
    if (dataEnd < 0) {
      final endStreamPos = latin.indexOf('endstream', dataStart);
      if (endStreamPos < 0) return null;
      dataEnd = endStreamPos;
      if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) dataEnd--;
      if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) dataEnd--;
    }

    return PdfObject(
      objNum: objNum,
      genNum: genNum,
      dictText: dictText,
      bodyText: '',
      streamBytes: Uint8List.sublistView(bytes, dataStart, dataEnd),
    );
  }

  final endObjPos = latin.indexOf('endobj', afterDict);
  if (endObjPos < 0) return null;
  final bodyText = latin.substring(pos, endObjPos).trim();

  return PdfObject(
    objNum: objNum,
    genNum: genNum,
    dictText: dictText,
    bodyText: bodyText,
  );
}

void _scanDirectObjects(
  Uint8List bytes,
  String latin,
  Map<int, PdfObject> out,
) {
  final re = RegExp(r'(?:^|\r|\n)(\d+)\s+(\d+)\s+obj\b');
  for (final m in re.allMatches(latin)) {
    final start =
        m.start + (latin[m.start] == '\n' || latin[m.start] == '\r' ? 1 : 0);
    final obj = _parseIndirectObjectAt(bytes, latin, start);
    if (obj != null) out[obj.objNum] = obj;
  }
}

void _unpackObjStm(
  String dictText,
  Uint8List decoded,
  Map<int, PdfObject> objects,
  Set<int> allowedIds,
) {
  final count = _dictIntValue(dictText, 'N');
  final first = _dictIntValue(dictText, 'First');
  if (count == null ||
      first == null ||
      count <= 0 ||
      first < 0 ||
      first > decoded.length) {
    return;
  }

  final header = latin1.decode(decoded.sublist(0, first));
  final nums = [
    for (final m in RegExp(r'\d+').allMatches(header)) int.parse(m.group(0)!),
  ];
  if (nums.length < count * 2) return;

  final full = latin1.decode(decoded);
  for (var i = 0; i < count; i++) {
    final objNum = nums[i * 2];
    if (!allowedIds.contains(objNum)) continue;
    final relOffset = nums[i * 2 + 1];
    final start = first + relOffset;
    final end = (i + 1 < count)
        ? first + nums[(i + 1) * 2 + 1]
        : decoded.length;
    if (start < 0 || end > full.length || start >= end) continue;
    final body = full.substring(start, end).trim();
    var dict = '';
    if (body.startsWith('<<')) {
      final close = _findMatchingDictEnd(body, 0);
      if (close > 0) dict = body.substring(2, close);
    }
    objects.putIfAbsent(
      objNum,
      () =>
          PdfObject(objNum: objNum, genNum: 0, dictText: dict, bodyText: body),
    );
  }
}

void _collectPages({
  required Map<int, PdfObject> objects,
  required int nodeId,
  required List<double> inheritedBox,
  required String inheritedResources,
  required int inheritedRotate,
  required Set<int> visited,
  required List<PdfPageInfo> out,
}) {
  if (!visited.add(nodeId)) return;
  final node = objects[nodeId];
  if (node == null) return;

  final type = _dictNameValue(node.dictText, 'Type');
  final box =
      _dictNumArray(node.dictText, 'CropBox') ??
      _dictNumArray(node.dictText, 'MediaBox') ??
      inheritedBox;
  final resDict =
      _resolveSubDict(objects, node.dictText, 'Resources') ??
      inheritedResources;
  final rotate = _dictIntValue(node.dictText, 'Rotate') ?? inheritedRotate;

  if (type == 'Pages') {
    final kidsRaw = _resolveArrayRaw(objects, node.dictText, 'Kids');
    if (kidsRaw == null) return;
    for (final ref in _extractRefs(kidsRaw)) {
      _collectPages(
        objects: objects,
        nodeId: ref,
        inheritedBox: box,
        inheritedResources: resDict,
        inheritedRotate: rotate,
        visited: visited,
        out: out,
      );
    }
    return;
  }

  if (type != 'Page') return;

  var widthPt = box.length >= 4 ? (box[2] - box[0]).abs() : 595.3;
  var heightPt = box.length >= 4 ? (box[3] - box[1]).abs() : 841.9;
  final normRotate = ((rotate % 360) + 360) % 360;
  if (normRotate == 90 || normRotate == 270) {
    final tmp = widthPt;
    widthPt = heightPt;
    heightPt = tmp;
  }

  final contentIds = <int>[];
  final contentsRef = _dictRefValue(node.dictText, 'Contents');
  if (contentsRef != null) {
    final id = _refObjNum(contentsRef);
    if (id != null) {
      final obj = objects[id];
      if (obj != null && obj.isStream) {
        contentIds.add(id);
      } else if (obj != null && obj.bodyText.startsWith('[')) {
        contentIds.addAll(_extractRefs(obj.bodyText));
      }
    }
  } else {
    final arr = _dictArrayRaw(node.dictText, 'Contents');
    if (arr != null) contentIds.addAll(_extractRefs(arr));
  }

  final originXPt = box.length >= 4 ? (box[0] < box[2] ? box[0] : box[2]) : 0.0;
  final originYPt = box.length >= 4 ? (box[1] < box[3] ? box[1] : box[3]) : 0.0;

  final colorSpaces = _resolveColorSpaces(objects, resDict);
  final fontMaps = _resolveFontToUnicode(objects, resDict);
  final xObjects = <int>[];
  final xObjectByName = <String, int>{};
  final xObjectMatrices = <int, List<double>>{};
  _collectFormXObjects(
    objects,
    resDict,
    xObjects,
    xObjectByName,
    xObjectMatrices,
    <int>{},
    colorSpaces,
    fontMaps,
  );

  out.add(
    PdfPageInfo(
      pageNumber: out.length + 1,
      objNum: nodeId,
      widthPt: widthPt > 0 ? widthPt : 595.3,
      heightPt: heightPt > 0 ? heightPt : 841.9,
      originXPt: originXPt,
      originYPt: originYPt,
      contentStreamIds: contentIds,
      xObjectIds: xObjects,
      xObjectByName: xObjectByName,
      xObjectMatrices: xObjectMatrices,
      colorSpaceComponents: colorSpaces,
      fontToUnicode: fontMaps,
    ),
  );
}

void _collectFormXObjects(
  Map<int, PdfObject> objects,
  String resDict,
  List<int> out,
  Map<String, int> byName,
  Map<int, List<double>> matrices,
  Set<int> seen,
  Map<String, int> colorSpaces,
  Map<String, PdfToUnicodeMap> fontMaps,
) {
  final xObjDict = _resolveSubDict(objects, resDict, 'XObject');
  if (xObjDict == null) return;

  final namedRe = RegExp(r'/([A-Za-z0-9_.\-+]+)\s+(\d+)\s+\d+\s+R\b');
  for (final m in namedRe.allMatches(xObjDict)) {
    final name = m.group(1)!;
    final ref = int.parse(m.group(2)!);
    final obj = objects[ref];
    if (obj == null || !obj.isStream) continue;
    if (_dictNameValue(obj.dictText, 'Subtype') != 'Form') continue;
    byName.putIfAbsent(name, () => ref);
    final mat = _dictNumArray(obj.dictText, 'Matrix');
    if (mat != null && mat.length == 6) {
      matrices[ref] = mat;
    }
    if (!seen.add(ref)) continue;
    out.add(ref);
    final childRes = _resolveSubDict(objects, obj.dictText, 'Resources');
    if (childRes != null) {
      colorSpaces.addAll(_resolveColorSpaces(objects, childRes));
      fontMaps.addAll(_resolveFontToUnicode(objects, childRes));
      _collectFormXObjects(
        objects,
        childRes,
        out,
        byName,
        matrices,
        seen,
        colorSpaces,
        fontMaps,
      );
    }
  }
}

Map<String, PdfToUnicodeMap> _resolveFontToUnicode(
  Map<int, PdfObject> objects,
  String resDict,
) {
  final result = <String, PdfToUnicodeMap>{};
  final fontDict = _resolveSubDict(objects, resDict, 'Font');
  if (fontDict == null) return result;

  final entryRe = RegExp(r'/([A-Za-z0-9_.\-+]+)\s+(\d+)\s+\d+\s+R\b');
  for (final m in entryRe.allMatches(fontDict)) {
    final fontName = m.group(1)!;
    final fontId = int.parse(m.group(2)!);
    final fontObj = objects[fontId];
    if (fontObj == null) continue;
    final toUniRef = _dictRefValue(fontObj.dictText, 'ToUnicode');
    if (toUniRef == null) continue;
    final toUniId = _refObjNum(toUniRef);
    final toUniObj = toUniId == null ? null : objects[toUniId];
    if (toUniObj == null || !toUniObj.isStream) continue;
    final decoded = inflatePdfStream(toUniObj);
    if (decoded == null) continue;
    final parsed = _parseToUnicodeCMap(latin1.decode(decoded));
    if (!parsed.isEmpty) result[fontName] = parsed;
  }
  return result;
}

PdfToUnicodeMap _parseToUnicodeCMap(String cmap) {
  final oneByte = <int, String>{};
  final twoByte = <int, String>{};

  void put(int code, int srcByteLen, String unicode) {
    if (unicode.isEmpty) return;
    if (srcByteLen >= 2) {
      twoByte[code] = unicode;
    } else {
      oneByte[code] = unicode;
    }
  }

  // ١ — beginbfchar ... endbfchar
  final bfCharBlock = RegExp(r'beginbfchar([\s\S]*?)endbfchar');
  final pairRe = RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>');
  for (final block in bfCharBlock.allMatches(cmap)) {
    for (final m in pairRe.allMatches(block.group(1)!)) {
      final srcHex = m.group(1)!;
      final dstHex = m.group(2)!;
      final code = int.tryParse(srcHex, radix: 16);
      if (code == null) continue;
      put(code, (srcHex.length + 1) ~/ 2, _hexToUtf16String(dstHex));
    }
  }

  // ٢ — beginbfrange ... endbfrange
  final bfRangeBlock = RegExp(r'beginbfrange([\s\S]*?)endbfrange');
  final rangeDirectRe = RegExp(
    r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
  );
  final rangeArrayRe = RegExp(
    r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[([^\]]+)\]',
  );
  for (final block in bfRangeBlock.allMatches(cmap)) {
    final body = block.group(1)!;
    for (final m in rangeArrayRe.allMatches(body)) {
      final srcHex = m.group(1)!;
      final start = int.tryParse(srcHex, radix: 16);
      final end = int.tryParse(m.group(2)!, radix: 16);
      if (start == null || end == null || end < start || end - start > 4096) {
        continue;
      }
      final byteLen = (srcHex.length + 1) ~/ 2;
      final dsts = [
        for (final d in RegExp(r'<([0-9A-Fa-f]+)>').allMatches(m.group(3)!))
          d.group(1)!,
      ];
      for (var i = 0; i < dsts.length && start + i <= end; i++) {
        put(start + i, byteLen, _hexToUtf16String(dsts[i]));
      }
    }
    for (final m in rangeDirectRe.allMatches(body)) {
      final srcHex = m.group(1)!;
      final start = int.tryParse(srcHex, radix: 16);
      final end = int.tryParse(m.group(2)!, radix: 16);
      final dstHex = m.group(3)!;
      if (start == null || end == null || end < start || end - start > 4096) {
        continue;
      }
      final byteLen = (srcHex.length + 1) ~/ 2;
      final baseUnits = _hexToUtf16Units(dstHex);
      if (baseUnits.isEmpty) continue;
      for (var code = start; code <= end; code++) {
        final delta = code - start;
        final units = List<int>.of(baseUnits);
        units[units.length - 1] = (units.last + delta) & 0xFFFF;
        put(code, byteLen, String.fromCharCodes(units));
      }
    }
  }

  return PdfToUnicodeMap(oneByte: oneByte, twoByte: twoByte);
}

List<int> _hexToUtf16Units(String hex) {
  final padded = hex.length.isOdd ? '${hex}0' : hex;
  if (padded.length == 2) {
    final v = int.tryParse(padded, radix: 16);
    return v == null ? const [] : [v];
  }
  final units = <int>[];
  for (var i = 0; i + 4 <= padded.length; i += 4) {
    final u = int.tryParse(padded.substring(i, i + 4), radix: 16);
    if (u != null) units.add(u);
  }
  return units;
}

String _hexToUtf16String(String hex) {
  final units = _hexToUtf16Units(hex);
  return units.isEmpty ? '' : String.fromCharCodes(units);
}

Map<String, int> _resolveColorSpaces(
  Map<int, PdfObject> objects,
  String resDict,
) {
  final result = <String, int>{};
  final csDict = _resolveSubDict(objects, resDict, 'ColorSpace');
  if (csDict == null) return result;

  // نلتقط `/Name ref` أو `/Name [/ICCBased ref]` أو `/Name /DeviceRGB`
  final nameEntry = RegExp(r'/([A-Za-z0-9_.\-+]+)\s+');
  var pos = 0;
  while (pos < csDict.length) {
    final m = nameEntry.matchAsPrefix(csDict, pos);
    if (m == null) {
      pos++;
      continue;
    }
    final csName = m.group(1)!;
    final rest = csDict.substring(m.end).trimLeft();
    if (rest.startsWith('/DeviceRGB') || rest.startsWith('/CalRGB')) {
      result[csName] = 3;
    } else if (rest.startsWith('/DeviceGray') || rest.startsWith('/CalGray')) {
      result[csName] = 1;
    } else if (rest.startsWith('/DeviceCMYK')) {
      result[csName] = 4;
    } else {
      final refMatch = RegExp(r'^(\d+)\s+\d+\s+R').firstMatch(rest);
      if (refMatch != null) {
        final target = objects[int.parse(refMatch.group(1)!)];
        if (target != null) {
          final n = _componentsOfColorSpaceBody(objects, target.bodyText);
          if (n != null) result[csName] = n;
        }
      } else if (rest.startsWith('[')) {
        final end = rest.indexOf(']');
        if (end > 0) {
          final n = _componentsOfColorSpaceBody(
            objects,
            rest.substring(0, end + 1),
          );
          if (n != null) result[csName] = n;
        }
      }
    }
    pos = m.end;
  }
  return result;
}

int? _componentsOfColorSpaceBody(Map<int, PdfObject> objects, String body) {
  if (body.contains('/DeviceRGB') || body.contains('/CalRGB')) return 3;
  if (body.contains('/DeviceGray') || body.contains('/CalGray')) return 1;
  if (body.contains('/DeviceCMYK')) return 4;
  if (body.contains('/ICCBased')) {
    final refs = _extractRefs(body);
    if (refs.isNotEmpty) {
      final icc = objects[refs.first];
      if (icc != null) {
        return _dictIntValue(icc.dictText, 'N');
      }
    }
  }
  return null;
}

// ── أدوات قراءة قواميس PDF ──────────────────────────────────────────

bool _isWs(int b) =>
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C || b == 0x00;

int _findMatchingDictEnd(String s, int openPos) {
  var depth = 0;
  var i = openPos;
  while (i + 1 < s.length) {
    final c = s.codeUnitAt(i);
    if (c == 0x28) {
      // تخطّي السلاسل النصّية `(...)` داخل القاموس
      i = _skipLiteralString(s, i);
      continue;
    }
    if (c == 0x3C && s.codeUnitAt(i + 1) == 0x3C) {
      depth++;
      i += 2;
      continue;
    }
    if (c == 0x3E && s.codeUnitAt(i + 1) == 0x3E) {
      depth--;
      if (depth == 0) return i;
      i += 2;
      continue;
    }
    i++;
  }
  return -1;
}

int _skipLiteralString(String s, int start) {
  var depth = 0;
  var i = start;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == 0x5C) {
      i += 2;
      continue;
    }
    if (c == 0x28) depth++;
    if (c == 0x29) {
      depth--;
      if (depth == 0) return i + 1;
    }
    i++;
  }
  return s.length;
}

/// يعيد فهرس بداية قيمة المفتاح [key] في المستوى الأعلى من القاموس [dict]،
/// متخطّيًا القواميس المتداخلة `<<...>>` والمصفوفات `[...]` والسلاسل `(...)`
/// والسلاسل الستّ عشرية `<...>` والتعليقات `%` فلا يلتقط تطابقًا زائفًا داخلها.
int? _topLevelValueStart(String dict, String key) {
  final n = dict.length;
  var i = 0;

  while (i < n) {
    final c = dict.codeUnitAt(i);
    if (_isWs(c)) {
      i++;
      continue;
    }
    if (c == 0x25) {
      // تعليق %
      while (i < n &&
          dict.codeUnitAt(i) != 0x0A &&
          dict.codeUnitAt(i) != 0x0D) {
        i++;
      }
      continue;
    }
    if (c != 0x2F) {
      // ليس مفتاحًا: نتخطّى الرمز/القيمة الحالية.
      i = _skipTopLevelValue(dict, i);
      continue;
    }
    // قراءة اسم المفتاح `/Name`
    final nameStart = i + 1;
    i++;
    while (i < n &&
        !_isWs(dict.codeUnitAt(i)) &&
        !_isPdfDelim(dict.codeUnitAt(i))) {
      i++;
    }
    final foundKey = dict.substring(nameStart, i);
    while (i < n && _isWs(dict.codeUnitAt(i))) {
      i++;
    }
    if (foundKey == key) return i;
    // نتخطّى قيمة هذا المفتاح بالكامل كي لا نقرأ مفاتيح داخلها.
    i = _skipTopLevelValue(dict, i);
  }
  return null;
}

bool _isPdfDelim(int b) =>
    b == 0x28 ||
    b == 0x29 ||
    b == 0x3C ||
    b == 0x3E ||
    b == 0x5B ||
    b == 0x5D ||
    b == 0x7B ||
    b == 0x7D ||
    b == 0x2F ||
    b == 0x25;

int _skipTopLevelValue(String s, int start) {
  final n = s.length;
  if (start >= n) return n;
  final c = s.codeUnitAt(start);
  if (c == 0x28) return _skipLiteralString(s, start);
  if (c == 0x3C) {
    if (start + 1 < n && s.codeUnitAt(start + 1) == 0x3C) {
      final end = _findMatchingDictEnd(s, start);
      return end < 0 ? n : end + 2;
    }
    var i = start + 1;
    while (i < n && s.codeUnitAt(i) != 0x3E) {
      i++;
    }
    return i < n ? i + 1 : n;
  }
  if (c == 0x5B) {
    var depth = 0;
    var i = start;
    while (i < n) {
      final ch = s.codeUnitAt(i);
      if (ch == 0x28) {
        i = _skipLiteralString(s, i);
        continue;
      }
      if (ch == 0x5B) depth++;
      if (ch == 0x5D) {
        depth--;
        if (depth == 0) return i + 1;
      }
      i++;
    }
    return n;
  }
  if (c == 0x2F) {
    var i = start + 1;
    while (i < n && !_isWs(s.codeUnitAt(i)) && !_isPdfDelim(s.codeUnitAt(i))) {
      i++;
    }
    return i;
  }
  // مرجع غير مباشر مثل `12 0 R`
  final refMatch = RegExp(r'^\d+\s+\d+\s+R\b').matchAsPrefix(s, start);
  if (refMatch != null) return refMatch.end;

  var i = start;
  while (i < n && !_isWs(s.codeUnitAt(i)) && !_isPdfDelim(s.codeUnitAt(i))) {
    i++;
  }
  return i == start ? start + 1 : i;
}

bool _hasDictKey(String dict, String key) =>
    _topLevelValueStart(dict, key) != null;

bool _isSignatureObject(String dict) =>
    (_dictNameValue(dict, 'Type') == 'Sig' ||
        _dictNameValue(dict, 'FT') == 'Sig') &&
    _hasDictKey(dict, 'ByteRange');

String? _dictNameValue(String dict, String key) {
  final pos = _topLevelValueStart(dict, key);
  if (pos == null || pos >= dict.length || dict.codeUnitAt(pos) != 0x2F) {
    return null;
  }
  final m = RegExp(r'/([A-Za-z0-9_.\-+]+)').matchAsPrefix(dict, pos);
  return m?.group(1);
}

int? _dictIntValue(String dict, String key) {
  final pos = _topLevelValueStart(dict, key);
  if (pos == null) return null;
  final m = RegExp(r'(-?\d+)(?!\s+\d+\s+R\b)').matchAsPrefix(dict, pos);
  return m == null ? null : int.tryParse(m.group(1)!);
}

String? _dictRefValue(String dict, String key) {
  final pos = _topLevelValueStart(dict, key);
  if (pos == null) return null;
  final m = RegExp(r'(\d+\s+\d+\s+R)\b').matchAsPrefix(dict, pos);
  return m?.group(1);
}

int? _refObjNum(String ref) =>
    RegExp(r'^(\d+)\s+\d+\s+R').firstMatch(ref.trim())?.group(1) != null
    ? int.tryParse(RegExp(r'^(\d+)').firstMatch(ref.trim())!.group(1)!)
    : null;

String? _dictArrayRaw(String dict, String key) {
  final pos = _topLevelValueStart(dict, key);
  if (pos == null || pos >= dict.length || dict.codeUnitAt(pos) != 0x5B) {
    return null;
  }
  final end = _skipTopLevelValue(dict, pos);
  if (end <= pos + 1 || dict.codeUnitAt(end - 1) != 0x5D) return null;
  return dict.substring(pos, end);
}

String? _resolveArrayRaw(Map<int, PdfObject> objects, String dict, String key) {
  final inline = _dictArrayRaw(dict, key);
  if (inline != null) return inline;
  final ref = _dictRefValue(dict, key);
  if (ref == null) return null;
  final id = _refObjNum(ref);
  final obj = id == null ? null : objects[id];
  return obj?.bodyText;
}

List<int>? _dictIntArray(String dict, String key) {
  final raw = _dictArrayRaw(dict, key);
  if (raw == null) return null;
  return [
    for (final m in RegExp(r'-?\d+').allMatches(raw)) int.parse(m.group(0)!),
  ];
}

List<double>? _dictNumArray(String dict, String key) {
  final raw = _dictArrayRaw(dict, key);
  if (raw == null) return null;
  return [
    for (final m in RegExp(r'[+-]?(?:\d+\.?\d*|\.\d+)').allMatches(raw))
      double.parse(m.group(0)!),
  ];
}

List<int> _extractRefs(String text) => [
  for (final m in RegExp(r'(\d+)\s+\d+\s+R').allMatches(text))
    int.parse(m.group(1)!),
];

String? _extractSubDict(String dict, String key) {
  final pos = _topLevelValueStart(dict, key);
  if (pos == null ||
      pos + 1 >= dict.length ||
      dict.codeUnitAt(pos) != 0x3C ||
      dict.codeUnitAt(pos + 1) != 0x3C) {
    return null;
  }
  final end = _findMatchingDictEnd(dict, pos);
  if (end < 0) return null;
  return dict.substring(pos + 2, end);
}

String? _resolveSubDict(Map<int, PdfObject> objects, String dict, String key) {
  final inline = _extractSubDict(dict, key);
  if (inline != null) return inline;
  final ref = _dictRefValue(dict, key);
  if (ref == null) return null;
  final id = _refObjNum(ref);
  return id == null ? null : objects[id]?.dictText;
}

List<String> _parseFilters(String dict) {
  final single = _dictNameValue(dict, 'Filter');
  if (single != null) return [single];
  final arr = _dictArrayRaw(dict, 'Filter');
  if (arr == null) return const [];
  return [
    for (final m in RegExp(r'/([A-Za-z0-9_.\-+]+)').allMatches(arr))
      m.group(1)!,
  ];
}
