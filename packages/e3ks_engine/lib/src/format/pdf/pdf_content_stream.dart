/// محلّل ومُعيد كتابة لتدفّق محتوى PDF (Content Stream).
///
/// يعمل بمحلّل رموز حقيقي (Tokenizer) يحترم السلاسل النصّية `(...)` والستّ
/// عشرية `<...>` والتعليقات `%` والصور المضمّنة `BI ... ID ... EI`، فلا يعبث
/// بأي نصّ أو بايت غير متعلق بأوامر اللون.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../inspect/color_usage.dart';
import '../../inspect/hex_color.dart';
import 'pdf_parser.dart';

/// ظهور لون واحد داخل تدفّق محتوى PDF.
final class PdfColorHit {
  PdfColorHit({required this.color, required this.role, this.sample});

  final HexColor color;
  final ColorRole role;
  String? sample;
}

/// مستطيل ملوّن مستخرَج للمعاينة (بإحداثيات الصفحة الحقيقية بعد تطبيق CTM).
final class PdfRectItem {
  const PdfRectItem({
    required this.xPt,
    required this.yPt,
    required this.widthPt,
    required this.heightPt,
    required this.order,
    this.fill,
    this.stroke,
  });

  final double xPt;
  final double yPt;
  final double widthPt;
  final double heightPt;
  final int order;
  final HexColor? fill;
  final HexColor? stroke;
}

/// مقطع نصّي مقروء مستخرَج للمعاينة بموضعه الحقيقي وترتيب رسمه.
final class PdfTextItem {
  const PdfTextItem({
    required this.text,
    required this.color,
    required this.order,
    this.xPt,
    this.yPt,
    this.sizePt,
  });

  final String text;
  final HexColor? color;
  final int order;
  final double? xPt;
  final double? yPt;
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

/// يفحص تدفّق محتوى PDF ويستخرج ألوانه وعناصر المعاينة بإحداثيات الصفحة الحقيقية.
///
/// إذا مُرّرت [resolveFormXObject]، تُستدعى عند كل أمر `/Name Do` لرسم تدفّق
/// `Form XObject` في موضعه الحقيقي ضمن ترتيب الرسم وبمصفوفة التحويل الحالية.
PdfStreamScan scanPdfStream(
  Uint8List streamBytes, {
  Map<String, int> colorSpaces = const {},
  Map<String, PdfToUnicodeMap> fontToUnicode = const {},
  ({Uint8List bytes, List<double>? matrix})? Function(String name)?
  resolveFormXObject,
}) {
  final hits = <PdfColorHit>[];
  final rects = <PdfRectItem>[];
  final texts = <PdfTextItem>[];
  final orderBox = [0];

  _scanStreamInto(
    streamBytes: streamBytes,
    colorSpaces: colorSpaces,
    fontToUnicode: fontToUnicode,
    resolveFormXObject: resolveFormXObject,
    initialState: _GState(),
    hits: hits,
    rects: rects,
    texts: texts,
    orderBox: orderBox,
    activeForms: <String>{},
    depth: 0,
  );

  return PdfStreamScan(hits: hits, rects: rects, texts: texts);
}

void _scanStreamInto({
  required Uint8List streamBytes,
  required Map<String, int> colorSpaces,
  required Map<String, PdfToUnicodeMap> fontToUnicode,
  required ({Uint8List bytes, List<double>? matrix})? Function(String name)?
  resolveFormXObject,
  required _GState initialState,
  required List<PdfColorHit> hits,
  required List<PdfRectItem> rects,
  required List<PdfTextItem> texts,
  required List<int> orderBox,
  required Set<String> activeForms,
  required int depth,
}) {
  final tokens = _tokenize(streamBytes);
  final stateStack = <_GState>[];
  var state = initialState.copy();
  var inText = false;
  var textMat = _Mat.identity;
  var lineMat = _Mat.identity;
  var textLeading = 0.0;

  PdfColorHit? pendingFillHit;
  final pendingRects = <(double, double, double, double)>[];
  final pendingPathPts = <(double, double)>[];
  var pathHasCurves = false;

  final operands = <_Token>[];

  void emitPendingPath(bool paintsFill, bool paintsStroke) {
    final toEmit = <(double, double, double, double)>[...pendingRects];
    // كثير من مولّدات PDF (Word/Chrome/Quartz) ترسم المستطيل بـ m l l l h f بدل re f.
    if (!pathHasCurves &&
        pendingPathPts.length >= 4 &&
        pendingPathPts.length <= 5) {
      final box = _rectFromAxisAlignedPath(pendingPathPts);
      if (box != null) toEmit.add(box);
    }
    for (final r in toEmit) {
      final t = state.ctm.transformRect(r.$1, r.$2, r.$3, r.$4);
      rects.add(
        PdfRectItem(
          xPt: t.$1,
          yPt: t.$2,
          widthPt: t.$3,
          heightPt: t.$4,
          order: orderBox[0]++,
          fill: paintsFill ? state.fillColor : null,
          stroke: paintsStroke ? state.strokeColor : null,
        ),
      );
    }
    pendingRects.clear();
    pendingPathPts.clear();
    pathHasCurves = false;
  }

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
      case 'cm':
        if (operands.length >= 6) {
          final n = operands.length;
          final a = _numOf(operands[n - 6]);
          final b = _numOf(operands[n - 5]);
          final c = _numOf(operands[n - 4]);
          final d = _numOf(operands[n - 3]);
          final e = _numOf(operands[n - 2]);
          final f = _numOf(operands[n - 1]);
          if (a != null &&
              b != null &&
              c != null &&
              d != null &&
              e != null &&
              f != null) {
            state.ctm = _Mat(a, b, c, d, e, f).multiply(state.ctm);
          }
        }
      case 'BT':
        inText = true;
        textMat = _Mat.identity;
        lineMat = _Mat.identity;
      case 'ET':
        inText = false;
      case 'Tf':
        if (operands.length >= 2) {
          final nameTok = operands[operands.length - 2];
          if (nameTok.kind == _TokKind.name) {
            state.fontName = nameTok.text.substring(1);
          }
          final sz = _numOf(operands[operands.length - 1]);
          if (sz != null && sz > 0) state.fontSize = sz;
        }
      case 'TL':
        if (operands.isNotEmpty) {
          final v = _numOf(operands.last);
          if (v != null) textLeading = v;
        }
      case 'Tm':
        if (operands.length >= 6) {
          final n = operands.length;
          final a = _numOf(operands[n - 6]);
          final b = _numOf(operands[n - 5]);
          final c = _numOf(operands[n - 4]);
          final d = _numOf(operands[n - 3]);
          final e = _numOf(operands[n - 2]);
          final f = _numOf(operands[n - 1]);
          if (a != null &&
              b != null &&
              c != null &&
              d != null &&
              e != null &&
              f != null) {
            textMat = _Mat(a, b, c, d, e, f);
            lineMat = textMat;
          }
        }
      case 'Td' || 'TD':
        if (operands.length >= 2) {
          final tx = _numOf(operands[operands.length - 2]);
          final ty = _numOf(operands[operands.length - 1]);
          if (tx != null && ty != null) {
            if (op == 'TD') textLeading = -ty;
            lineMat = _Mat.translate(tx, ty).multiply(lineMat);
            textMat = lineMat;
          }
        }
      case 'T*':
        lineMat = _Mat.translate(0, -textLeading).multiply(lineMat);
        textMat = lineMat;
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
      case 'm' || 'l':
        if (operands.length >= 2) {
          final x = _numOf(operands[operands.length - 2]);
          final y = _numOf(operands[operands.length - 1]);
          if (x != null && y != null && pendingPathPts.length < 8) {
            pendingPathPts.add((x, y));
          }
        }
      case 'c' || 'v' || 'y':
        pathHasCurves = true;
      case 'f' || 'F' || 'f*' || 'S' || 's' || 'B' || 'B*' || 'b' || 'b*':
        final paintsFill = op != 'S' && op != 's';
        final paintsStroke = op != 'f' && op != 'F' && op != 'f*';
        emitPendingPath(paintsFill, paintsStroke);
      case 'Do':
        if (resolveFormXObject != null &&
            depth < 8 &&
            operands.isNotEmpty &&
            operands.last.kind == _TokKind.name) {
          final formName = operands.last.text.substring(1);
          if (activeForms.add(formName)) {
            final form = resolveFormXObject(formName);
            if (form != null) {
              final childState = state.copy();
              final m = form.matrix;
              if (m != null && m.length == 6) {
                childState.ctm = _Mat(
                  m[0],
                  m[1],
                  m[2],
                  m[3],
                  m[4],
                  m[5],
                ).multiply(childState.ctm);
              }
              _scanStreamInto(
                streamBytes: form.bytes,
                colorSpaces: colorSpaces,
                fontToUnicode: fontToUnicode,
                resolveFormXObject: resolveFormXObject,
                initialState: childState,
                hits: hits,
                rects: rects,
                texts: texts,
                orderBox: orderBox,
                activeForms: activeForms,
                depth: depth + 1,
              );
            }
            activeForms.remove(formName);
          }
        }
      case 'n':
        pendingRects.clear();
        pendingPathPts.clear();
        pathHasCurves = false;
      case 'Tj' || 'TJ' || "'" || '"':
        if (op == "'" || op == '"') {
          lineMat = _Mat.translate(0, -textLeading).multiply(lineMat);
          textMat = lineMat;
        }
        final cmap = state.fontName == null
            ? null
            : fontToUnicode[state.fontName!];
        final sample = _extractReadableText(op, operands, toUnicode: cmap);
        if (sample != null && sample.isNotEmpty) {
          final shortSample = sample.length <= 60
              ? sample
              : '${sample.substring(0, 59)}…';
          if (pendingFillHit != null && pendingFillHit.sample == null) {
            // إذا تلا اللون نصّ مباشرة فدوره نصّ حتى لو ضُبط قبل BT.
            if (pendingFillHit.role == ColorRole.shapeFill) {
              final idx = hits.lastIndexOf(pendingFillHit);
              if (idx >= 0) {
                pendingFillHit = PdfColorHit(
                  color: pendingFillHit.color,
                  role: ColorRole.text,
                  sample: shortSample,
                );
                hits[idx] = pendingFillHit;
              }
            } else {
              pendingFillHit.sample = shortSample;
            }
          }
          final pos = state.ctm.transformPoint(textMat.e, textMat.f);
          final effSize =
              ((state.fontSize ?? 11.0) * textMat.scaleY * state.ctm.scaleY)
                  .abs();
          texts.add(
            PdfTextItem(
              text: sample,
              color: state.fillColor,
              order: orderBox[0]++,
              xPt: pos.$1,
              yPt: pos.$2,
              sizePt: effSize > 1.0 ? effSize : state.fontSize,
            ),
          );
        }
    }

    operands.clear();
  }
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

final class _Mat {
  const _Mat(this.a, this.b, this.c, this.d, this.e, this.f);

  static const _Mat identity = _Mat(1, 0, 0, 1, 0, 0);

  factory _Mat.translate(double tx, double ty) => _Mat(1, 0, 0, 1, tx, ty);

  final double a, b, c, d, e, f;

  double get scaleY => math.sqrt(c * c + d * d);

  _Mat multiply(_Mat other) => _Mat(
    a * other.a + b * other.c,
    a * other.b + b * other.d,
    c * other.a + d * other.c,
    c * other.b + d * other.d,
    e * other.a + f * other.c + other.e,
    e * other.b + f * other.d + other.f,
  );

  (double, double) transformPoint(double x, double y) =>
      (a * x + c * y + e, b * x + d * y + f);

  (double, double, double, double) transformRect(
    double x,
    double y,
    double w,
    double h,
  ) {
    final p1 = transformPoint(x, y);
    final p2 = transformPoint(x + w, y);
    final p3 = transformPoint(x, y + h);
    final p4 = transformPoint(x + w, y + h);
    final minX = math.min(math.min(p1.$1, p2.$1), math.min(p3.$1, p4.$1));
    final maxX = math.max(math.max(p1.$1, p2.$1), math.max(p3.$1, p4.$1));
    final minY = math.min(math.min(p1.$2, p2.$2), math.min(p3.$2, p4.$2));
    final maxY = math.max(math.max(p1.$2, p2.$2), math.max(p3.$2, p4.$2));
    return (minX, minY, maxX - minX, maxY - minY);
  }
}

(double, double, double, double)? _rectFromAxisAlignedPath(
  List<(double, double)> pts,
) {
  final unique = <(double, double)>[];
  for (final p in pts) {
    if (unique.isNotEmpty &&
        (unique.first.$1 - p.$1).abs() < 0.5 &&
        (unique.first.$2 - p.$2).abs() < 0.5) {
      continue;
    }
    unique.add(p);
  }
  if (unique.length != 4) return null;
  var minX = unique.first.$1, maxX = minX;
  var minY = unique.first.$2, maxY = minY;
  for (final p in unique) {
    if (p.$1 < minX) minX = p.$1;
    if (p.$1 > maxX) maxX = p.$1;
    if (p.$2 < minY) minY = p.$2;
    if (p.$2 > maxY) maxY = p.$2;
  }
  for (final p in unique) {
    final onX = (p.$1 - minX).abs() < 0.5 || (p.$1 - maxX).abs() < 0.5;
    final onY = (p.$2 - minY).abs() < 0.5 || (p.$2 - maxY).abs() < 0.5;
    if (!onX || !onY) return null;
  }
  return (minX, minY, maxX - minX, maxY - minY);
}

final class _GState {
  String? fillCs;
  String? strokeCs;
  bool fillCsDirty = false;
  bool strokeCsDirty = false;
  HexColor? fillColor;
  HexColor? strokeColor;
  String? fontName;
  double? fontSize;
  _Mat ctm = _Mat.identity;

  _GState copy() => _GState()
    ..fillCs = fillCs
    ..strokeCs = strokeCs
    ..fillCsDirty = fillCsDirty
    ..strokeCsDirty = strokeCsDirty
    ..fillColor = fillColor
    ..strokeColor = strokeColor
    ..fontName = fontName
    ..fontSize = fontSize
    ..ctm = ctm;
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

String? _extractReadableText(
  String op,
  List<_Token> operands, {
  PdfToUnicodeMap? toUnicode,
}) {
  final buf = StringBuffer();
  void appendString(_Token t) {
    if (t.kind != _TokKind.string) return;
    final rawBytes = _decodePdfStringBytes(t.text);
    if (rawBytes.isEmpty) return;
    if (toUnicode != null) {
      buf.write(toUnicode.decode(rawBytes));
    } else if (rawBytes.length >= 2 &&
        rawBytes[0] == 0xFE &&
        rawBytes[1] == 0xFF) {
      // UTF-16BE مع BOM
      final units = <int>[];
      for (var i = 2; i + 1 < rawBytes.length; i += 2) {
        units.add((rawBytes[i] << 8) | rawBytes[i + 1]);
      }
      buf.write(String.fromCharCodes(units));
    } else if (t.text.startsWith('(')) {
      buf.write(latin1.decode(rawBytes));
    }
  }

  if (op == 'TJ') {
    for (final o in operands) {
      if (o.kind == _TokKind.array) {
        final inner = _tokenize(Uint8List.fromList(latin1.encode(o.text)));
        for (final it in inner) {
          if (it.kind == _TokKind.number) {
            final kern = double.tryParse(it.text);
            if (kern != null && kern < -180) buf.write(' ');
          } else {
            appendString(it);
          }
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
    final isArabic =
        (code >= 0x0600 && code <= 0x06FF) ||
        (code >= 0x0750 && code <= 0x077F) ||
        (code >= 0x08A0 && code <= 0x08FF) ||
        (code >= 0xFB50 && code <= 0xFDFF) ||
        (code >= 0xFE70 && code <= 0xFEFF);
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
  if (nonSpace == 0 || (toUnicode == null && alphaNum * 2 < nonSpace)) {
    return null;
  }
  return cleaned;
}

Uint8List _decodePdfStringBytes(String raw) {
  if (raw.startsWith('(') && raw.endsWith(')')) {
    final inner = raw.substring(1, raw.length - 1);
    final out = <int>[];
    for (var i = 0; i < inner.length; i++) {
      final c = inner.codeUnitAt(i);
      if (c == 0x5C && i + 1 < inner.length) {
        i++;
        final next = inner.codeUnitAt(i);
        // تهريب ثماني `\ddd` (1 إلى 3 أرقام 0..7)
        if (next >= 0x30 && next <= 0x37) {
          var oct = next - 0x30;
          for (var k = 0; k < 2 && i + 1 < inner.length; k++) {
            final d = inner.codeUnitAt(i + 1);
            if (d >= 0x30 && d <= 0x37) {
              oct = (oct << 3) | (d - 0x30);
              i++;
            } else {
              break;
            }
          }
          out.add(oct & 0xFF);
        } else {
          switch (next) {
            case 0x6E: // n
              out.add(0x0A);
            case 0x72: // r
              out.add(0x0D);
            case 0x74: // t
              out.add(0x09);
            case 0x62: // b
              out.add(0x08);
            case 0x66: // f
              out.add(0x0C);
            case 0x0D:
              if (i + 1 < inner.length && inner.codeUnitAt(i + 1) == 0x0A) i++;
            case 0x0A:
              break;
            default:
              out.add(next & 0xFF);
          }
        }
      } else {
        out.add(c & 0xFF);
      }
    }
    return Uint8List.fromList(out);
  }
  if (raw.startsWith('<') && raw.endsWith('>') && !raw.startsWith('<<')) {
    final hex = raw.substring(1, raw.length - 1).replaceAll(RegExp(r'\s+'), '');
    if (hex.isEmpty) return Uint8List(0);
    final padded = hex.length.isOdd ? '${hex}0' : hex;
    final out = <int>[];
    for (var i = 0; i + 1 < padded.length; i += 2) {
      final b = int.tryParse(padded.substring(i, i + 2), radix: 16);
      if (b != null) out.add(b);
    }
    return Uint8List.fromList(out);
  }
  return Uint8List(0);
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
