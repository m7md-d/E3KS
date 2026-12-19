/// استخراج نموذج المعاينة لصفحات PDF.
///
/// يرسم مقاس الصفحة الحقيقي (`/MediaBox`) مع المستطيلات الملوّنة والنصوص
/// المقروءة، وعندما تكون الصفحة مرسومة بمسارات متجهية أو خطوط مشفّرة بـCMap
/// يعرض بطاقات ألوانها الفعلية فتتحدّث لحظيًا عند تبديل أي لون (قبل/بعد).
library;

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
    final blocks = <PreviewBlock>[];
    final seenColors = <HexColor>{};

    final streamIds = [...page.contentStreamIds, ...page.xObjectIds];
    final texts = <PdfTextItem>[];
    final rects = <PdfRectItem>[];

    for (final id in streamIds) {
      final raw = doc.decodeStream(id);
      if (raw == null) continue;
      final scan = scanPdfStream(raw, colorSpaces: page.colorSpaceComponents);
      for (final hit in scan.hits) {
        seenColors.add(hit.color);
      }
      rects.addAll(scan.rects);
      texts.addAll(scan.texts);
    }

    // ١ — المستطيلات الملوّنة الظاهرة بمواضعها الحقيقية (مع قلب محور Y من PDF).
    for (final rect in rects.take(24)) {
      final fill = rect.fill ?? rect.stroke;
      if (fill == null) continue;
      final w = rect.widthPt.abs();
      final h = rect.heightPt.abs();
      if (w < 4 || h < 2) continue;
      final x = rect.widthPt >= 0 ? rect.xPt : rect.xPt + rect.widthPt;
      final yBottom = rect.heightPt >= 0 ? rect.yPt : rect.yPt + rect.heightPt;
      final top = (page.heightPt - (yBottom + h)).clamp(0.0, page.heightPt);
      blocks.add(
        ShapeBlock(
          paragraphs: const [],
          fill: fill,
          frame: BlockFrame(
            leftPt: x.clamp(0.0, page.widthPt),
            topPt: top,
            widthPt: w.clamp(4.0, page.widthPt),
            heightPt: h.clamp(2.0, page.heightPt),
          ),
        ),
      );
    }

    // ٢ — الفقرات النصّية المقروءة بألوانها الحقيقية.
    for (final item in texts.take(40)) {
      blocks.add(
        ParagraphBlock(
          PreviewParagraph(
            runs: [
              PreviewRun(
                text: item.text,
                color: item.color,
                sizePt: item.sizePt?.clamp(8.0, 36.0),
              ),
            ],
            spaceAfterPt: 6,
          ),
        ),
      );
    }

    // ٣ — إن خلت الصفحة من نصّ مقروء ومستطيلات (مثل ملفات CMap أو مسارات
    // متجهية معقّدة)، نعرض أشرطة تمثل ألوان الصفحة الفعلية لتظهر التغييرات
    // قبل/بعد بوضوح بدل صفحة بيضاء كاذبة (`00` §5).
    if (blocks.isEmpty && seenColors.isNotEmpty) {
      for (final color in seenColors.take(12)) {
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
        geometry: PageGeometry(
          widthPt: page.widthPt,
          heightPt: page.heightPt,
          marginTopPt: 40,
          marginRightPt: 40,
          marginBottomPt: 40,
          marginLeftPt: 40,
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
