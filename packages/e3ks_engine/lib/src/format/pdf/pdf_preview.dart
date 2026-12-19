/// استخراج نموذج المعاينة لصفحات PDF.
///
/// يرسم مقاس الصفحة الحقيقي (`/MediaBox` بعد `/Rotate`) بترتيب الرسم الفعلي
/// للـPDF (بما في ذلك استدعاء `Form XObject` عند `/Name Do` بمصفوفته وموضعه):
/// - لا يرسم أي مستطيل أبيض (`#FFFFFF`) إلّا إذا كان بطاقة صغيرة فوق خلفية
///   ملوّنة، فلا يغطّي غطاءُ الخلفية البيضاء الصفحةَ أو النصّ أبدًا.
/// - لا يحوّل الإطارات المرسومة بحدٍّ فقط (`S`/`s`) إلى صناديق مصمتة.
/// - يفكّ نصوص `/ToUnicode` بمواضعها الحقيقية من مصفوفتي `cm` و`Tm`/`Td`.
/// - يعرض بطاقات ألوان الصفحة بوضوح إن خلت الصفحة من مستطيلات ملوّنة أو نصوص
///   مقروءة، فلا تظهر ورقة بيضاء كاذبة (`00` §5).
library;

import 'dart:math' as math;

import '../../inspect/hex_color.dart';
import '../../preview/preview_model.dart';
import 'pdf_content_stream.dart';
import 'pdf_parser.dart';

/// يبني [DocumentPreview] من مستند PDF مفتوح.
DocumentPreview buildPdfPreview(PdfDocument doc, {int? maxPages}) {
  final limit = maxPages != null && maxPages < doc.pages.length
      ? maxPages
      : doc.pages.length;
  final pages = <PreviewPage>[];

  for (var i = 0; i < limit; i++) {
    final page = doc.pages[i];
    final seenColors = <HexColor>{};

    final invokedXObjects = <int>{};
    ({List<double>? matrix, dynamic bytes})? resolveFormRaw(String name) {
      final id = page.xObjectByName[name];
      if (id == null) return null;
      final raw = doc.decodeStream(id);
      if (raw == null) return null;
      invokedXObjects.add(id);
      return (bytes: raw, matrix: page.xObjectMatrices[id]);
    }

    final items = <_DrawItem>[];
    var orderOffset = 0;

    for (final id in page.contentStreamIds) {
      final raw = doc.decodeStream(id);
      if (raw == null) continue;
      final scan = scanPdfStream(
        raw,
        colorSpaces: page.colorSpaceComponents,
        fontToUnicode: page.fontToUnicode,
        resolveFormXObject: (name) {
          final f = resolveFormRaw(name);
          if (f == null) return null;
          return (bytes: f.bytes, matrix: f.matrix);
        },
      );
      for (final hit in scan.hits) {
        seenColors.add(hit.color);
      }
      var maxLocal = 0;
      for (final r in scan.rects) {
        if (r.order > maxLocal) maxLocal = r.order;
        items.add(_DrawRect(r.order + orderOffset, r));
      }
      for (final t in scan.texts) {
        if (t.order > maxLocal) maxLocal = t.order;
        items.add(_DrawText(t.order + orderOffset, t));
      }
      orderOffset += maxLocal + 1;
    }

    // أي Form XObject لم يُستدعَ عبر Do (مثلًا تدفّق صفحة فارغ) نجمع ألوانه أيضًا.
    for (final xId in page.xObjectIds) {
      if (invokedXObjects.contains(xId)) continue;
      final raw = doc.decodeStream(xId);
      if (raw == null) continue;
      final scan = scanPdfStream(
        raw,
        colorSpaces: page.colorSpaceComponents,
        fontToUnicode: page.fontToUnicode,
      );
      for (final hit in scan.hits) {
        seenColors.add(hit.color);
      }
    }

    items.sort((a, b) => a.order.compareTo(b.order));

    final blocks = <PreviewBlock>[];
    final drawnColoredBoxes = <(double, double, double, double)>[];
    final pageArea = page.widthPt * page.heightPt;
    var shapeCount = 0;
    var textBlockCount = 0;
    var visibleNonWhiteCount = 0;

    final pendingTextLine = <PdfTextItem>[];

    void flushTextLine() {
      if (pendingTextLine.isEmpty || textBlockCount >= 80) {
        pendingTextLine.clear();
        return;
      }
      final sorted = List<PdfTextItem>.of(pendingTextLine)
        ..sort((a, b) => (a.xPt ?? 0).compareTo(b.xPt ?? 0));

      final fontSize = (sorted.first.sizePt ?? 11.0).clamp(7.0, 42.0);
      final minX = sorted
          .map((t) => (t.xPt ?? 40.0) - page.originXPt)
          .reduce(math.min);
      final baseY =
          sorted
              .map((t) => (t.yPt ?? 0.0) - page.originYPt)
              .reduce((a, b) => a + b) /
          sorted.length;

      // تحويل خطّ الأساس (y من أسفل الصفحة في PDF) إلى الحافة العليا في المعاينة.
      final topPt = (page.heightPt - baseY - fontSize * 1.15)
          .clamp(0.0, math.max(0.0, page.heightPt - fontSize))
          .toDouble();
      final leftPt = minX
          .clamp(0.0, math.max(0.0, page.widthPt - 24))
          .toDouble();
      final availWidth = math.max(40.0, page.widthPt - leftPt - 8);

      final lineIsVisualArabic = sorted.any(
        (t) => _hasArabicPresentationForms(t.text),
      );
      final lineHasLatin = sorted.any((t) => _hasLatin(t.text));
      final ordered = (lineIsVisualArabic && !lineHasLatin)
          ? sorted.reversed.toList()
          : sorted;

      final runs = <PreviewRun>[];
      final combinedText = StringBuffer();
      for (var k = 0; k < ordered.length; k++) {
        final item = ordered[k];
        final decoded = _hasArabicPresentationForms(item.text)
            ? _reverseCodeUnits(item.text)
            : item.text;
        final needsSpace =
            k > 0 &&
            !_endsWithSpace(combinedText.toString()) &&
            !decoded.startsWith(' ') &&
            _shouldInsertSpace(ordered[k - 1], item, fontSize);
        final txt = needsSpace ? ' $decoded' : decoded;
        combinedText.write(txt);
        runs.add(
          PreviewRun(
            text: txt,
            color: item.color,
            sizePt: (item.sizePt ?? fontSize).clamp(7.0, 42.0),
          ),
        );
      }

      final full = combinedText.toString();
      final isRtl = _hasArabic(full);

      blocks.add(
        ShapeBlock(
          paragraphs: [
            PreviewParagraph(
              runs: runs,
              isRtl: isRtl,
              spaceAfterPt: 0,
              lineHeight: 1.15,
            ),
          ],
          frame: BlockFrame(
            leftPt: leftPt,
            topPt: topPt,
            widthPt: availWidth,
            heightPt: fontSize * 1.35,
          ),
        ),
      );
      textBlockCount++;
      visibleNonWhiteCount++;
      pendingTextLine.clear();
    }

    for (final item in items) {
      switch (item) {
        case _DrawRect(:final rect):
          // لا نحوّل إطار حدود فارغ (`S`/`s`) إلى صندوق مصمت يغطّي ما بداخله.
          final fill = rect.fill;
          if (fill == null) continue;

          final w = rect.widthPt.abs();
          final h = rect.heightPt.abs();
          if (w < 3 || h < 1.5) continue;

          final rawX =
              (rect.widthPt >= 0 ? rect.xPt : rect.xPt + rect.widthPt) -
              page.originXPt;
          final rawYBottom =
              (rect.heightPt >= 0 ? rect.yPt : rect.yPt + rect.heightPt) -
              page.originYPt;

          // اقتصاص المستطيل على حدود الصفحة الحقيقية.
          final x0 = rawX.clamp(0.0, page.widthPt);
          final x1 = (rawX + w).clamp(0.0, page.widthPt);
          final y0 = rawYBottom.clamp(0.0, page.heightPt);
          final y1 = (rawYBottom + h).clamp(0.0, page.heightPt);
          final cw = x1 - x0;
          final ch = y1 - y0;
          if (cw < 3 || ch < 1.5) continue;

          final top = (page.heightPt - y1).clamp(0.0, page.heightPt).toDouble();
          final isNearWhite = fill.relativeLuminance > 0.985;
          final areaRatio = pageArea > 0 ? (cw * ch) / pageArea : 0.0;

          // مستطيل أبيض (`#FFFFFF`) على ورقة بيضاء لا يُضاف إلّا إن كان بطاقة
          // صغيرة (< 35% من الصفحة) تقع فوق شكل ملوّن سابق — فيستحيل أن يغطّي
          // غطاءُ خلفية أبيض محتوى الصفحة.
          if (isNearWhite) {
            if (areaRatio >= 0.35) continue;
            final overlapsColored = drawnColoredBoxes.any(
              (b) => _boxesOverlap(x0, top, cw, ch, b.$1, b.$2, b.$3, b.$4),
            );
            if (!overlapsColored) continue;
          }

          if (shapeCount >= 60) continue;

          // نفصل سطر النص المعلّق قبل الشكل الجديد للحفاظ على ترتيب الطبقات الحقيقي.
          flushTextLine();

          blocks.add(
            ShapeBlock(
              paragraphs: const [],
              fill: fill,
              frame: BlockFrame(
                leftPt: x0,
                topPt: top,
                widthPt: cw,
                heightPt: ch,
              ),
            ),
          );
          shapeCount++;
          if (!isNearWhite) {
            drawnColoredBoxes.add((x0, top, cw, ch));
            visibleNonWhiteCount++;
          }

        case _DrawText(:final text):
          if (pendingTextLine.isNotEmpty) {
            final prev = pendingTextLine.last;
            final prevY = prev.yPt;
            final curY = text.yPt;
            final tol = math.max(4.0, (prev.sizePt ?? 11.0) * 0.45);
            final sameLine =
                prevY != null && curY != null && (prevY - curY).abs() <= tol;
            if (!sameLine) {
              flushTextLine();
            }
          }
          pendingTextLine.add(text);
      }
    }
    flushTextLine();

    final bool useCanvasMode = visibleNonWhiteCount > 0;
    if (!useCanvasMode) {
      blocks.clear();
      // إن خلت الصفحة من مستطيلات ملوّنة أو نصوص مقروءة (مثل مسارات منحنية
      // أو خطوط مرسومة كمتجهات)، نعرض شرائط ألوان الصفحة الفعلية بوضوح
      // فتتحدّث لحظيًا في قبل/بعد بدل ورقة بيضاء فارغة (`00` §5).
      final nonWhiteColors = seenColors
          .where((c) => c.relativeLuminance <= 0.985)
          .toList();
      final displayColors = nonWhiteColors.isNotEmpty
          ? nonWhiteColors
          : seenColors.toList();
      for (final color in displayColors.take(16)) {
        blocks.add(
          ParagraphBlock(
            PreviewParagraph(
              fill: color,
              runs: [
                PreviewRun(
                  text: color.value,
                  color: color.relativeLuminance > 0.4
                      ? HexColor.tryParse('1A1A1A')
                      : HexColor.tryParse('FFFFFF'),
                  sizePt: 11,
                ),
              ],
              spaceAfterPt: 8,
            ),
          ),
        );
      }
    }

    pages.add(
      PreviewPage(
        number: page.pageNumber,
        blocks: blocks,
        // في وضع اللوحة (Canvas) الهوامش صفر كي تتطابق الإحداثيات تمامًا مع
        // الصفحة تمامًا كما في PowerPoint؛ وفي وضع الشرائط المتدفّقة نترك هامشًا مريحًا.
        geometry: PageGeometry(
          widthPt: page.widthPt,
          heightPt: page.heightPt,
          marginTopPt: useCanvasMode ? 0 : 40,
          marginRightPt: useCanvasMode ? 0 : 40,
          marginBottomPt: useCanvasMode ? 0 : 40,
          marginLeftPt: useCanvasMode ? 0 : 40,
        ),
      ),
    );
  }

  return DocumentPreview(
    sections: [
      PreviewSection(
        partName: 'pdf/pages',
        kind: PreviewSectionKind.body,
        pages: pages,
        truncated: limit < doc.pages.length,
      ),
    ],
  );
}

sealed class _DrawItem {
  const _DrawItem(this.order);
  final int order;
}

final class _DrawRect extends _DrawItem {
  const _DrawRect(super.order, this.rect);
  final PdfRectItem rect;
}

final class _DrawText extends _DrawItem {
  const _DrawText(super.order, this.text);
  final PdfTextItem text;
}

bool _boxesOverlap(
  double x1,
  double y1,
  double w1,
  double h1,
  double x2,
  double y2,
  double w2,
  double h2,
) => x1 < x2 + w2 && x1 + w1 > x2 && y1 < y2 + h2 && y1 + h1 > y2;

bool _endsWithSpace(String s) => s.isEmpty || s.endsWith(' ');

bool _shouldInsertSpace(PdfTextItem prev, PdfTextItem cur, double fontSize) {
  // إذا كان أحد المقطعين حرفًا مفردًا (شائع في تفكيك الحروف العربية) نتجنّب
  // حشر فراغات مفتعلة إلّا إن كان الفارق الأفقي كبيرًا بوضوح.
  final px = prev.xPt;
  final cx = cur.xPt;
  if (px != null && cx != null) {
    final dx = (cx - px).abs();
    final approxPrevWidth = prev.text.length * fontSize * 0.45;
    if (dx - approxPrevWidth < fontSize * 0.25) return false;
  }
  return prev.text.length > 1 || cur.text.length > 1;
}

bool _hasArabic(String s) {
  for (final code in s.runes) {
    if ((code >= 0x0600 && code <= 0x06FF) ||
        (code >= 0xFB50 && code <= 0xFDFF) ||
        (code >= 0xFE70 && code <= 0xFEFF)) {
      return true;
    }
  }
  return false;
}

bool _hasArabicPresentationForms(String s) {
  for (final code in s.runes) {
    if ((code >= 0xFB50 && code <= 0xFDFF) ||
        (code >= 0xFE70 && code <= 0xFEFF)) {
      return true;
    }
  }
  return false;
}

bool _hasLatin(String s) {
  for (final code in s.runes) {
    if ((code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A)) {
      return true;
    }
  }
  return false;
}

String _reverseCodeUnits(String s) =>
    String.fromCharCodes(s.runes.toList().reversed);
