/// نقطة الدخول الكاملة لصيغة PDF داخل المحرّك: فحص، معاينة، تبديل، وبوابة تحقّق.
///
/// يلتزم بـADR 0007 والقاعدة `00` §١/١:
/// - يبدّل الألوان المتجهية والنصوص فقط (لا يلمس الخطوط المضمّنة أو الصور).
/// - يرفض PDF المشفّر أو الموقَّع رقميًا أو التالف قبل أي كتابة.
/// - يعيد فتح المخرج والتحقّق من سلامة `xref` والصفحات والتدفّقات قبل تسليمه.
library;

import 'dart:typed_data';

import '../../diagnostics/engine_issue.dart';
import '../../diagnostics/engine_result.dart';
import '../../inspect/hex_color.dart';
import '../../inspect/inspection_report.dart';
import '../../inspect/part_class.dart';
import '../../inspect/usage_accumulator.dart';
import '../../pipeline/restyle.dart';
import '../../preview/preview_model.dart';
import '../../transform/style_plan.dart';
import '../../transform/transform_report.dart';
import '../document_format.dart';
import 'pdf_content_stream.dart';
import 'pdf_parser.dart';
import 'pdf_preview.dart';
import 'pdf_writer.dart';

/// يفحص مستند PDF ويُرجع تقرير الألوان والأجزاء المفحوصة.
EngineResult<InspectionReport> inspectPdf(Uint8List bytes) {
  final opened = PdfDocument.open(bytes);
  if (opened case Failed(:final issues)) return Failed(issues);
  final doc = (opened as Ok<PdfDocument>).value;

  final colors = <HexColor, ColorAccumulator>{};
  final scannedParts = <String>[];
  final visitedXObjects = <int>{};

  for (final page in doc.pages) {
    final pagePart = 'pdf/page-${page.pageNumber}';
    scannedParts.add(pagePart);
    final ctx = ScanContext(pagePart, PartClass.content);

    for (final streamId in page.contentStreamIds) {
      final raw = doc.decodeStream(streamId);
      if (raw == null) continue;
      final scan = scanPdfStream(
        raw,
        colorSpaces: page.colorSpaceComponents,
        fontToUnicode: page.fontToUnicode,
      );
      for (final hit in scan.hits) {
        colors
            .putIfAbsent(hit.color, ColorAccumulator.new)
            .record(ctx, hit.role, themed: false, sample: hit.sample);
      }
    }

    for (final xId in page.xObjectIds) {
      if (!visitedXObjects.add(xId)) continue;
      final xPart = 'pdf/xobject-$xId';
      scannedParts.add(xPart);
      final xCtx = ScanContext(xPart, PartClass.content);
      final raw = doc.decodeStream(xId);
      if (raw == null) continue;
      final scan = scanPdfStream(
        raw,
        colorSpaces: page.colorSpaceComponents,
        fontToUnicode: page.fontToUnicode,
      );
      for (final hit in scan.hits) {
        colors
            .putIfAbsent(hit.color, ColorAccumulator.new)
            .record(xCtx, hit.role, themed: false, sample: hit.sample);
      }
    }
  }

  return Ok(
    InspectionReport(
      colors: buildColors(colors),
      fonts: const [],
      marks: const [],
      scannedParts: scannedParts,
      embeddedFonts: const [],
    ),
  );
}

/// يبني معاينة لمستند PDF.
EngineResult<DocumentPreview> previewPdf(Uint8List bytes, {int? maxPages}) {
  final opened = PdfDocument.open(bytes);
  if (opened case Failed(:final issues)) return Failed(issues);
  final doc = (opened as Ok<PdfDocument>).value;
  return Ok(buildPdfPreview(doc, maxPages: maxPages));
}

/// يبدّل ألوان مستند PDF وفق [plan] بالتحديث التزايدي، ويتحقّق من المخرج قبل
/// تسليمه.
EngineResult<RestyleOutcome> restylePdf(Uint8List source, StylePlan plan) {
  final opened = PdfDocument.open(source);
  if (opened case Failed(:final issues)) return Failed(issues);
  final doc = (opened as Ok<PdfDocument>).value;

  final modifiedStreams = <int, Uint8List>{};
  final colorCounts = <HexColor, int>{};
  final changedParts = <String>[];
  final processedStreams = <int>{};

  void processStream(
    int streamId,
    String partLabel,
    Map<String, int> colorSpaces,
  ) {
    if (!processedStreams.add(streamId)) return;
    final raw = doc.decodeStream(streamId);
    if (raw == null) return;
    final rewritten = rewritePdfStream(
      raw,
      plan.colors,
      colorSpaces: colorSpaces,
    );
    if (rewritten.replacements == 0) return;
    modifiedStreams[streamId] = rewritten.bytes;
    if (!changedParts.contains(partLabel)) changedParts.add(partLabel);
    for (final e in rewritten.countsByColor.entries) {
      colorCounts[e.key] = (colorCounts[e.key] ?? 0) + e.value;
    }
  }

  for (final page in doc.pages) {
    final pagePart = 'pdf/page-${page.pageNumber}';
    for (final streamId in page.contentStreamIds) {
      processStream(streamId, pagePart, page.colorSpaceComponents);
    }
    for (final xId in page.xObjectIds) {
      processStream(xId, 'pdf/xobject-$xId', page.colorSpaceComponents);
    }
  }

  final unmatched = {
    for (final key in plan.colors.keys)
      if (!colorCounts.containsKey(key)) key,
  };

  final outputBytes = writePdfIncrementalUpdate(doc, modifiedStreams);

  // بوابة التحقّق بعد البناء (`00` §١/١): إعادة فتح كاملة للمخرج والتحقّق من
  // سلامة `xref` وعدد الصفحات وإمكانية فك ضغط كل تدفّق عُدّل.
  if (modifiedStreams.isNotEmpty) {
    final verified = PdfDocument.open(outputBytes);
    if (verified case Failed(:final issues)) return Failed(issues);
    final outDoc = (verified as Ok<PdfDocument>).value;
    if (outDoc.pages.length != doc.pages.length) {
      return Failed([
        EngineIssue(
          code: IssueCode.malformedPdf,
          detail:
              'page count mismatch after update: '
              '${outDoc.pages.length} != ${doc.pages.length}',
        ),
      ]);
    }
    for (final id in modifiedStreams.keys) {
      if (outDoc.decodeStream(id) == null) {
        return Failed([
          EngineIssue(
            code: IssueCode.malformedPdf,
            part: 'pdf/object-$id',
            detail: 'modified PDF stream failed post-build decode verification',
          ),
        ]);
      }
    }
  }

  final warnings = <EngineIssue>[
    for (final missing in unmatched)
      EngineIssue(
        code: IssueCode.unmatchedMapping,
        severity: IssueSeverity.warning,
        args: {'color': missing.value},
        detail: 'planned color ${missing.value} not found in PDF',
      ),
  ];

  final report = TransformReport(
    colorReplacements: Map.unmodifiable(colorCounts),
    fontReplacements: const {},
    themeAttributesRemoved: 0,
    markRemovals: const {},
    changedParts: List.unmodifiable(changedParts),
    unmatchedColors: Set.unmodifiable(unmatched),
    preservedFonts: const {},
  );

  return Ok(
    RestyleOutcome(bytes: outputBytes, report: report, format: FormatId.pdf),
    warnings: warnings,
  );
}
