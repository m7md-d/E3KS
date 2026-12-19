/// محلّل ومُعيد كتابة لتدفّق محتوى PDF (Content Stream).
///
/// يعمل بمحلّل رموز حقيقي (Tokenizer) يحترم السلاسل النصّية `(...)` والستّ
/// عشرية `<...>` والتعليقات `%` والصور المضمّنة `BI ... ID ... EI`، فلا يعبث
/// بأي نصّ أو بايت غير متعلق بأوامر اللون.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../inspect/color_usage.dart';
import '../../inspect/hex_color.dart';

/// ظهور لون واحد داخل تدفّق محتوى PDF.
final class PdfColorHit {
  PdfColorHit({required this.color, required this.role, this.sample});

  final HexColor color;
  final ColorRole role;
  String? sample;
}

/// مستطيل ملوّن مستخرَج للمعاينة.
final class PdfRectItem {
  const PdfRectItem({
    required this.xPt,
    required this.yPt,
    required this.widthPt,
    required this.heightPt,
    this.fill,
    this.stroke,
  });

  final double xPt;
  final double yPt;
  final double widthPt;
  final double heightPt;
  final HexColor? fill;
  final HexColor? stroke;
}

/// مقطع نصّي مقروء مستخرَج للمعاينة.
final class PdfTextItem {
  const PdfTextItem({required this.text, required this.color, this.sizePt});

  final String text;
  final HexColor? color;
  final double? sizePt;
}

/// حصيلة فحص تدفّق واحد.
final class PdfStreamScan {
  const PdfStreamScan({
    required this.hits,
    required this.rects,
    required this.texts,
  });

  final List<PdfColorHit> hits;
  final List<PdfRectItem> rects;
  final List<PdfTextItem> texts;
}

/// حصيلة إعادة كتابة تدفّق واحد.
final class PdfStreamRewrite {
  const PdfStreamRewrite({
    required this.bytes,
    required this.replacements,
    required this.countsByColor,
  });

  final Uint8List bytes;
  final int replacements;
  final Map<HexColor, int> countsByColor;
}

/// يفحص تدفّق محتوى PDF ويستخرج ألوانه وعناصر المعاينة.
PdfStreamScan scanPdfStream(
  Uint8List streamBytes, {
  Map<String, int> colorSpaces = const {},
}) {
  final tokens = _tokenize(streamBytes);
  final hits = <PdfColorHit>[];
  final rects = <PdfRectItem>[];
  final texts = <PdfTextItem>[];

  final stateStack = <_GState>[];
  var state = _GState();
  var inText = false;
  PdfColorHit? pendingFillHit;
  final pendingRects = <(double, double, double, double)>[];

  final operands = <_Token>[];

  for (final tok in tokens) {
    if (tok.kind != _TokKind.operator) {
      operands.add(tok);
      continue;
    }

    final op = tok.text;
    switch (op) {
      case 'q':
        stateStack.add(state.copy());
      case 'Q':
        if (stateStack.isNotEmpty) state = stateStack.removeLast();
      case 'BT':
        inText = true;
      case 'ET':
        inText = false;
      case 'Tf':
        if (operands.length >= 2) {
          final sz = _numOf(operands[operands.length - 1]);
          if (sz != null && sz > 0) state.fontSize = sz;
        }
      case 'cs':
        if (operands.isNotEmpty && operands.last.kind == _TokKind.name) {
          state.fillCs = operands.last.text.substring(1);
        }
      case 'CS':
        if (operands.isNotEmpty && operands.last.kind == _TokKind.name) {
          state.strokeCs = operands.last.text.substring(1);
        }
      case 'rg' ||
          'RG' ||
          'g' ||
          'G' ||
          'k' ||
          'K' ||
          'sc' ||
          'SC' ||
          'scn' ||
          'SCN':
        final isStroke =
            op == 'RG' || op == 'G' || op == 'K' || op == 'SC' || op == 'SCN';
        if (op == 'rg') state.fillCs = 'DeviceRGB';
        if (op == 'RG') state.strokeCs = 'DeviceRGB';
        if (op == 'g') state.fillCs = 'DeviceGray';
        if (op == 'G') state.strokeCs = 'DeviceGray';
        if (op == 'k') state.fillCs = 'DeviceCMYK';
        if (op == 'K') state.strokeCs = 'DeviceCMYK';
        final csName = isStroke ? state.strokeCs : state.fillCs;
        final color = _decodeColorOp(op, operands, csName, colorSpaces);
        if (color != null) {
          final role = isStroke
              ? ColorRole.border
              : (inText ? ColorRole.text : ColorRole.shapeFill);
          final hit = PdfColorHit(color: color, role: role);
          hits.add(hit);
          if (isStroke) {
            state.strokeColor = color;
          } else {
            state.fillColor = color;
            pendingFillHit = hit;
          }
        }
      case 're':
        if (operands.length >= 4) {
          final n = operands.length;
          final x = _numOf(operands[n - 4]);
          final y = _numOf(operands[n - 3]);
          final w = _numOf(operands[n - 2]);
          final h = _numOf(operands[n - 1]);
          if (x != null && y != null && w != null && h != null) {
            pendingRects.add((x, y, w, h));
          }
        }
      case 'f' || 'F' || 'f*' || 'S' || 's' || 'B' || 'B*' || 'b' || 'b*':
        final paintsFill = op != 'S' && op != 's';
        final paintsStroke = op != 'f' && op != 'F' && op != 'f*';
        for (final r in pendingRects) {
          rects.add(
            PdfRectItem(
              xPt: r.$1,
              yPt: r.$2,
              widthPt: r.$3,
              heightPt: r.$4,
              fill: paintsFill ? state.fillColor : null,
              stroke: paintsStroke ? state.strokeColor : null,
            ),
          );
        }
        pendingRects.clear();
      case 'n':
        pendingRects.clear();
      case 'Tj' || 'TJ' || "'" || '"':
        final sample = _extractReadableText(op, operands);
        if (sample != null && sample.isNotEmpty) {
          if (pendingFillHit != null && pendingFillHit.sample == null) {
            // إذا تلا اللون نصّ مباشرة فدوره نصّ حتى لو ضُبط قبل BT.
            if (pendingFillHit.role == ColorRole.shapeFill) {
              final idx = hits.lastIndexOf(pendingFillHit);
              if (idx >= 0) {
                pendingFillHit = PdfColorHit(
                  color: pendingFillHit.color,
                  role: ColorRole.text,
                  sample: sample,
                );
                hits[idx] = pendingFillHit;
              }
            } else {
              pendingFillHit.sample = sample;
            }
          }
          texts.add(
            PdfTextItem(
              text: sample,
              color: state.fillColor,
              sizePt: state.fontSize,
            ),
          );
        }
    }

    operands.clear();
  }

  return PdfStreamScan(hits: hits, rects: rects, texts: texts);
}

/// يعيد كتابة أوامر الألوان المطابقة في [colorMap] بدقّة بايتية دون المساس
/// بباقي التدفّق.
PdfStreamRewrite rewritePdfStream(
  Uint8List streamBytes,
  Map<HexColor, HexColor> colorMap, {
  Map<String, int> colorSpaces = const {},
}) {
  if (colorMap.isEmpty) {
    return PdfStreamRewrite(
      bytes: streamBytes,
      replacements: 0,
      countsByColor: const {},
    );
  }

  final tokens = _tokenize(streamBytes);
  final stateStack = <_GState>[];
  var state = _GState();
  final operands = <_Token>[];
  final edits = <({int start, int end, String replacement})>[];
  final counts = <HexColor, int>{};

  for (final tok in tokens) {
    if (tok.kind != _TokKind.operator) {
      operands.add(tok);
      continue;
    }

    final op = tok.text;
    switch (op) {
      case 'q':
        stateStack.add(state.copy());
      case 'Q':
        if (stateStack.isNotEmpty) state = stateStack.removeLast();
      case 'cs':
        if (operands.isNotEmpty && operands.last.kind == _TokKind.name) {
          state.fillCs = operands.last.text.substring(1);
          state.fillCsDirty = false;
        }
      case 'CS':
        if (operands.isNotEmpty && operands.last.kind == _TokKind.name) {
          state.strokeCs = operands.last.text.substring(1);
          state.strokeCsDirty = false;
        }
      case 'rg' ||
          'RG' ||
          'g' ||
          'G' ||
          'k' ||
          'K' ||
          'sc' ||
          'SC' ||
          'scn' ||
          'SCN':
        final isStroke =
            op == 'RG' || op == 'G' || op == 'K' || op == 'SC' || op == 'SCN';
        final isScopedOp =
            op == 'sc' || op == 'SC' || op == 'scn' || op == 'SCN';
        final origCs = switch (op) {
          'rg' || 'RG' => 'DeviceRGB',
          'g' || 'G' => 'DeviceGray',
          'k' || 'K' => 'DeviceCMYK',
          _ => isStroke ? state.strokeCs : state.fillCs,
        };
        final decoded = _decodeColorOpWithSpan(
          op,
          operands,
          tok,
          origCs,
          colorSpaces,
        );
        final target = decoded == null ? null : colorMap[decoded.color];
        if (decoded != null && target != null && target != decoded.color) {
          final rgbOp = isStroke ? 'RG' : 'rg';
          edits.add((
            start: decoded.start,
            end: decoded.end,
            replacement: '${_formatRgb(target)} $rgbOp',
          ));
          counts[decoded.color] = (counts[decoded.color] ?? 0) + 1;
          // تبديل لون من فضاء غير DeviceRGB إلى rg/RG يغيّر الفضاء الجاري في PDF
          // إلى DeviceRGB؛ نحفظ الفضاء الأصلي لنستعيده قبل أي sc/SC لاحق لم يُبدَّل.
          if (isStroke) {
            state.strokeCs = origCs;
            state.strokeCsDirty = origCs != null && origCs != 'DeviceRGB';
          } else {
            state.fillCs = origCs;
            state.fillCsDirty = origCs != null && origCs != 'DeviceRGB';
          }
        } else if (isScopedOp) {
          final isDirty = isStroke ? state.strokeCsDirty : state.fillCsDirty;
          if (isDirty && origCs != null) {
            final insertAt =
                decoded?.start ??
                (operands.isNotEmpty ? operands.first.start : tok.start);
            final csOp = isStroke ? 'CS' : 'cs';
            edits.add((
              start: insertAt,
              end: insertAt,
              replacement: '/$origCs $csOp ',
            ));
            if (isStroke) {
              state.strokeCsDirty = false;
            } else {
              state.fillCsDirty = false;
            }
          }
        } else {
          // rg/g/k أو RG/G/K غير مبدَّلة تعيد ضبط فضاء اللون صراحةً.
          if (isStroke) {
            state.strokeCs = origCs;
            state.strokeCsDirty = false;
          } else {
            state.fillCs = origCs;
            state.fillCsDirty = false;
          }
        }
    }

    operands.clear();
  }

  if (edits.isEmpty) {
    return PdfStreamRewrite(
      bytes: streamBytes,
      replacements: 0,
      countsByColor: const {},
    );
  }

  final out = BytesBuilder(copy: false);
  var cursor = 0;
  for (final edit in edits) {
    if (edit.start > cursor) {
      out.add(Uint8List.sublistView(streamBytes, cursor, edit.start));
    }
    out.add(latin1.encode(edit.replacement));
    cursor = edit.end;
  }
  if (cursor < streamBytes.length) {
    out.add(Uint8List.sublistView(streamBytes, cursor));
  }

  final total = counts.values.fold(0, (a, b) => a + b);
  return PdfStreamRewrite(
    bytes: out.takeBytes(),
    replacements: total,
    countsByColor: counts,
  );
}

// ── حالة الرسوميات وتحويل الألوان ──────────────────────────────────

final class _GState {
  String? fillCs;
  String? strokeCs;
  bool fillCsDirty = false;
  bool strokeCsDirty = false;
  HexColor? fillColor;
  HexColor? strokeColor;
  double? fontSize;

  _GState copy() => _GState()
    ..fillCs = fillCs
    ..strokeCs = strokeCs
    ..fillCsDirty = fillCsDirty
    ..strokeCsDirty = strokeCsDirty
    ..fillColor = fillColor
    ..strokeColor = strokeColor
    ..fontSize = fontSize;
}

HexColor? _decodeColorOp(
  String op,
  List<_Token> operands,
  String? csName,
  Map<String, int> colorSpaces,
) => _decodeColorOpWithSpan(
  op,
  operands,
  const _Token(_TokKind.operator, '', 0, 0),
  csName,
  colorSpaces,
)?.color;

({HexColor color, int start, int end})? _decodeColorOpWithSpan(
  String op,
  List<_Token> operands,
  _Token opToken,
  String? csName,
  Map<String, int> colorSpaces,
) {
  switch (op) {
    case 'rg' || 'RG':
      if (operands.length < 3) return null;
      final first = operands.length - 3;
      final r = _numOf(operands[first]);
      final g = _numOf(operands[first + 1]);
      final b = _numOf(operands[first + 2]);
      if (r == null || g == null || b == null) return null;
      return (
        color: _rgbToHex(r, g, b),
        start: operands[first].start,
        end: opToken.end,
      );

    case 'g' || 'G':
      if (operands.isEmpty) return null;
      final gray = _numOf(operands.last);
      if (gray == null) return null;
      return (
        color: _rgbToHex(gray, gray, gray),
        start: operands.last.start,
        end: opToken.end,
      );

    case 'k' || 'K':
      if (operands.length < 4) return null;
      final first = operands.length - 4;
      final c = _numOf(operands[first]);
      final m = _numOf(operands[first + 1]);
      final y = _numOf(operands[first + 2]);
      final k = _numOf(operands[first + 3]);
      if (c == null || m == null || y == null || k == null) return null;
      return (
        color: _cmykToHex(c, m, y, k),
        start: operands[first].start,
        end: opToken.end,
      );

    case 'sc' || 'SC' || 'scn' || 'SCN':
      // نتخطّى أنماط التظليل (Pattern) التي تنتهي باسم `/P1`.
      if (operands.isEmpty || operands.last.kind == _TokKind.name) return null;
      if (csName == 'Pattern') return null;

      final nums = <(_Token, double)>[];
      for (var i = operands.length - 1; i >= 0; i--) {
        final v = _numOf(operands[i]);
        if (v == null) break;
        nums.add((operands[i], v));
      }
      final ordered = nums.reversed.toList();
      final declaredN = csName == null ? null : colorSpaces[csName];
      final count = declaredN ?? ordered.length;
      if (ordered.length < count) return null;

      final slice = ordered.sublist(ordered.length - count);
      final HexColor? hex = switch (count) {
        1 => _rgbToHex(slice[0].$2, slice[0].$2, slice[0].$2),
        3 => _rgbToHex(slice[0].$2, slice[1].$2, slice[2].$2),
        4 => _cmykToHex(slice[0].$2, slice[1].$2, slice[2].$2, slice[3].$2),
        _ => null,
      };
      if (hex == null) return null;
      return (color: hex, start: slice.first.$1.start, end: opToken.end);
  }
  return null;
}

HexColor _rgbToHex(double r, double g, double b) {
  String ch(double v) =>
      (v.clamp(0.0, 1.0) * 255).round().toRadixString(16).padLeft(2, '0');
  return HexColor.tryParse('${ch(r)}${ch(g)}${ch(b)}')!;
}

HexColor _cmykToHex(double c, double m, double y, double k) {
  final cc = c.clamp(0.0, 1.0);
  final mm = m.clamp(0.0, 1.0);
  final yy = y.clamp(0.0, 1.0);
  final kk = k.clamp(0.0, 1.0);
  return _rgbToHex(
    (1 - cc) * (1 - kk),
    (1 - mm) * (1 - kk),
    (1 - yy) * (1 - kk),
  );
}

String _formatRgb(HexColor color) {
  String fmt(int byte) {
    final s = (byte / 255.0).toStringAsFixed(4);
    return s.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  final r = int.parse(color.value.substring(1, 3), radix: 16);
  final g = int.parse(color.value.substring(3, 5), radix: 16);
  final b = int.parse(color.value.substring(5, 7), radix: 16);
  return '${fmt(r)} ${fmt(g)} ${fmt(b)}';
}

double? _numOf(_Token tok) =>
    tok.kind == _TokKind.number ? double.tryParse(tok.text) : null;

String? _extractReadableText(String op, List<_Token> operands) {
  final buf = StringBuffer();
  void appendString(_Token t) {
    if (t.kind != _TokKind.string) return;
    final decoded = _decodePdfString(t.text);
    buf.write(decoded);
  }

  if (op == 'TJ') {
    for (final o in operands) {
      if (o.kind == _TokKind.array) {
        final inner = _tokenize(Uint8List.fromList(latin1.encode(o.text)));
        for (final it in inner) {
          appendString(it);
        }
      }
    }
  } else {
    for (final o in operands) {
      appendString(o);
    }
  }

  final cleaned = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.isEmpty) return null;
  // نحتفظ بالعيّنة فقط إن كانت حروفًا مقروءة (ليست رموز تحكّم أو معرّفات CMap
  // خام مثل `!"#$%&` التي تولّدها خطوط macOS/CoreGraphics المقتطعة).
  var printable = 0;
  var alphaNum = 0;
  var nonSpace = 0;
  for (final code in cleaned.runes) {
    final isAsciiPrintable = code >= 0x20 && code <= 0x7E;
    final isArabic = code >= 0x0600 && code <= 0x06FF;
    if (isAsciiPrintable || isArabic) {
      printable++;
    }
    if (code != 0x20) {
      nonSpace++;
      final isLetterOrDigit =
          (code >= 0x30 && code <= 0x39) ||
          (code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A) ||
          isArabic;
      if (isLetterOrDigit) alphaNum++;
    }
  }
  if (printable < cleaned.runes.length * 0.7) return null;
  if (nonSpace == 0 || alphaNum * 2 < nonSpace) return null;
  return cleaned.length <= 60 ? cleaned : '${cleaned.substring(0, 59)}…';
}

String _decodePdfString(String raw) {
  if (raw.startsWith('(') && raw.endsWith(')')) {
    final inner = raw.substring(1, raw.length - 1);
    final out = StringBuffer();
    for (var i = 0; i < inner.length; i++) {
      final c = inner[i];
      if (c == r'\' && i + 1 < inner.length) {
        i++;
        switch (inner[i]) {
          case 'n':
            out.write(' ');
          case 'r':
            out.write(' ');
          case 't':
            out.write(' ');
          case '(':
            out.write('(');
          case ')':
            out.write(')');
          case r'\':
            out.write(r'\');
          default:
            out.write(inner[i]);
        }
      } else {
        out.write(c);
      }
    }
    return out.toString();
  }
  return '';
}

// ── محلّل الرموز (PDF Content Stream Tokenizer) ─────────────────────

enum _TokKind { number, name, string, array, dict, operator }

final class _Token {
  const _Token(this.kind, this.text, this.start, this.end);
  final _TokKind kind;
  final String text;
  final int start;
  final int end;
}

List<_Token> _tokenize(Uint8List bytes) {
  final tokens = <_Token>[];
  final n = bytes.length;
  var i = 0;
  var inInlineImage = false;

  bool isWs(int b) =>
      b == 0x20 ||
      b == 0x09 ||
      b == 0x0A ||
      b == 0x0D ||
      b == 0x0C ||
      b == 0x00;

  bool isDelim(int b) =>
      b == 0x28 || // (
      b == 0x29 || // )
      b == 0x3C || // <
      b == 0x3E || // >
      b == 0x5B || // [
      b == 0x5D || // ]
      b == 0x7B || // {
      b == 0x7D || // }
      b == 0x2F || // /
      b == 0x25; // %

  while (i < n) {
    final b = bytes[i];
    if (isWs(b)) {
      i++;
      continue;
    }
    // تعليق `%` حتى نهاية السطر
    if (b == 0x25) {
      while (i < n && bytes[i] != 0x0A && bytes[i] != 0x0D) {
        i++;
      }
      continue;
    }
    // سلسلة نصّية `(...)` بأقواس متوازنة
    if (b == 0x28) {
      final start = i;
      var depth = 0;
      while (i < n) {
        if (bytes[i] == 0x5C) {
          i += 2;
          continue;
        }
        if (bytes[i] == 0x28) depth++;
        if (bytes[i] == 0x29) {
          depth--;
          if (depth == 0) {
            i++;
            break;
          }
        }
        i++;
      }
      final end = i <= n ? i : n;
      tokens.add(
        _Token(
          _TokKind.string,
          latin1.decode(Uint8List.sublistView(bytes, start, end)),
          start,
          end,
        ),
      );
      continue;
    }
    // قاموس `<< ... >>` أو سلسلة سداسية `<...>`
    if (b == 0x3C) {
      final start = i;
      if (i + 1 < n && bytes[i + 1] == 0x3C) {
        var depth = 0;
        while (i + 1 < n) {
          if (bytes[i] == 0x3C && bytes[i + 1] == 0x3C) {
            depth++;
            i += 2;
            continue;
          }
          if (bytes[i] == 0x3E && bytes[i + 1] == 0x3E) {
            depth--;
            i += 2;
            if (depth == 0) break;
            continue;
          }
          i++;
        }
        if (depth > 0) i = n;
        final end = i <= n ? i : n;
        tokens.add(
          _Token(
            _TokKind.dict,
            latin1.decode(Uint8List.sublistView(bytes, start, end)),
            start,
            end,
          ),
        );
      } else {
        i++;
        while (i < n && bytes[i] != 0x3E) {
          i++;
        }
        if (i < n) i++;
        tokens.add(
          _Token(
            _TokKind.string,
            latin1.decode(Uint8List.sublistView(bytes, start, i)),
            start,
            i,
          ),
        );
      }
      continue;
    }
    // مصفوفة `[...]`
    if (b == 0x5B) {
      final start = i;
      var depth = 0;
      while (i < n) {
        if (bytes[i] == 0x28) {
          // سلسلة داخل مصفوفة (شائع في TJ)
          var sDepth = 0;
          while (i < n) {
            if (bytes[i] == 0x5C) {
              i += 2;
              continue;
            }
            if (bytes[i] == 0x28) sDepth++;
            if (bytes[i] == 0x29) {
              sDepth--;
              if (sDepth == 0) {
                i++;
                break;
              }
            }
            i++;
          }
          continue;
        }
        if (bytes[i] == 0x5B) depth++;
        if (bytes[i] == 0x5D) {
          depth--;
          i++;
          if (depth == 0) break;
          continue;
        }
        i++;
      }
      final end = i <= n ? i : n;
      final innerEnd = (end > start + 1 && bytes[end - 1] == 0x5D)
          ? end - 1
          : end;
      final innerStart = start + 1 <= innerEnd ? start + 1 : innerEnd;
      tokens.add(
        _Token(
          _TokKind.array,
          latin1.decode(Uint8List.sublistView(bytes, innerStart, innerEnd)),
          start,
          end,
        ),
      );
      continue;
    }
    // اسم `/Name`
    if (b == 0x2F) {
      final start = i;
      i++;
      while (i < n && !isWs(bytes[i]) && !isDelim(bytes[i])) {
        i++;
      }
      tokens.add(
        _Token(
          _TokKind.name,
          latin1.decode(Uint8List.sublistView(bytes, start, i)),
          start,
          i,
        ),
      );
      continue;
    }
    // رمز عادي (رقم أو عامل)
    final start = i;
    while (i < n && !isWs(bytes[i]) && !isDelim(bytes[i])) {
      i++;
    }
    if (i == start) {
      i++;
      continue;
    }
    final word = latin1.decode(Uint8List.sublistView(bytes, start, i));
    if (word == 'BI') {
      inInlineImage = true;
    }
    // صورة مضمّنة `BI ... ID <binary> EI`: نتخطّى بايتاتها الخام بالكامل.
    if (word == 'ID' && inInlineImage) {
      inInlineImage = false;
      // نبحث عن `EI` مسبوقًا بفراغ ومتبوعًا بفراغ أو فاصل أو نهاية التدفّق.
      var p = i + 1;
      var foundEi = false;
      while (p + 2 <= n) {
        if (bytes[p] == 0x45 &&
            bytes[p + 1] == 0x49 &&
            isWs(bytes[p - 1]) &&
            (p + 2 == n || isWs(bytes[p + 2]) || isDelim(bytes[p + 2]))) {
          p += 2;
          foundEi = true;
          break;
        }
        p++;
      }
      i = foundEi ? p : n;
      continue;
    }
    final isNumber = _numberPattern.hasMatch(word);
    tokens.add(
      _Token(isNumber ? _TokKind.number : _TokKind.operator, word, start, i),
    );
  }

  return tokens;
}

final _numberPattern = RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)$');
