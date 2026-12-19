/// المسار الكامل: افتح ← تعرّف على الصيغة ← بدّل ← تحقّق ← ابنِ.
///
/// الترتيب ملزِم. **لا يُبنى مخرج لم يمرّ على البوابة** (`00` §١/٢).
///
/// المسار **لا يعرف صيغة OOXML بعينها**: كل ما يخصّ docx/pptx يسكن خلف عقد
/// [DocumentFormat]، فيما تُوجَّه ملفّات PDF (غير الـZIP) إلى مسارها المعزول
/// خلف [inspectBytes] و[previewBytes] و[restyle] (ADR 0007).
library;

import 'dart:typed_data';

import '../diagnostics/engine_issue.dart';
import '../diagnostics/engine_result.dart';
import '../format/document_format.dart';
import '../format/format_registry.dart';
import '../format/pdf/pdf_engine.dart';
import '../format/pdf/pdf_parser.dart';
import '../inspect/inspection_report.dart';
import '../package/document_package.dart';
import '../preview/preview_model.dart';
import '../transform/style_plan.dart';
import '../transform/transform_report.dart';
import '../validate/package_gate.dart';

/// مخرج ناجح: البايتات الجاهزة للكتابة، ومعها تقرير بما جرى.
final class RestyleOutcome {
  const RestyleOutcome({
    required this.bytes,
    required this.report,
    required this.format,
  });

  final Uint8List bytes;
  final TransformReport report;
  final FormatId format;
}

/// نتيجة فحص بايتات مستند بأي صيغة مدعومة (OOXML أو PDF).
final class PreviewOutcome {
  const PreviewOutcome({required this.format, required this.preview});

  final FormatId format;
  final DocumentPreview preview;
}

/// يفحص مستندًا من بايتاته الخام بأي صيغة مدعومة دون الحاجة لمعرفة نوعه مسبقًا.
EngineResult<InspectionReport> inspectBytes(Uint8List source) {
  if (isPdfBytes(source)) return inspectPdf(source);

  final opened = DocumentPackage.open(source);
  if (opened case Failed(:final issues)) return Failed(issues);
  final package = (opened as Ok<DocumentPackage>).value;

  final detected = formatFor(package);
  if (detected case Failed(:final issues)) return Failed(issues);
  return (detected as Ok<DocumentFormat>).value.inspect(package);
}

/// يستخرج نموذج المعاينة وصيغة المستند من بايتاته الخام.
EngineResult<PreviewOutcome> previewBytes(Uint8List source, {int? maxPages}) {
  if (isPdfBytes(source)) {
    final res = previewPdf(source, maxPages: maxPages);
    if (res case Failed(:final issues)) return Failed(issues);
    return Ok(
      PreviewOutcome(
        format: FormatId.pdf,
        preview: (res as Ok<DocumentPreview>).value,
      ),
    );
  }

  final opened = DocumentPackage.open(source);
  if (opened case Failed(:final issues)) return Failed(issues);
  final package = (opened as Ok<DocumentPackage>).value;

  final detected = formatFor(package);
  if (detected case Failed(:final issues)) return Failed(issues);
  final format = (detected as Ok<DocumentFormat>).value;
  return Ok(
    PreviewOutcome(
      format: format.id,
      preview: format.preview(package, maxPages: maxPages),
    ),
  );
}

/// يعيد تنسيق مستند وفق [plan] ويُرجع بايتات جاهزة للكتابة.
///
/// المحرّك لا يكتب على القرص — هذا شأن المستدعي (`00` §4).
EngineResult<RestyleOutcome> restyle(Uint8List source, StylePlan plan) {
  if (isPdfBytes(source)) return restylePdf(source, plan);

  final opened = DocumentPackage.open(source);
  if (opened case Failed(:final issues)) return Failed(issues);
  final package = (opened as Ok<DocumentPackage>).value;

  final detected = formatFor(package);
  if (detected case Failed(:final issues)) return Failed(issues);
  final format = (detected as Ok<DocumentFormat>).value;

  final applied = format.transform(package, plan);
  if (applied case Failed(:final issues)) return Failed(issues);
  final report = (applied as Ok<TransformReport>).value;

  // حارس العزل: صيغة لا تكتب إلا فيما تملك. خللٌ هنا خطأ برمجي عندنا،
  // ويوقف الكتابة قبل أن يصل إلى ملفّ المستخدم.
  final foreign = [
    for (final part in package.touchedParts)
      if (!format.owns(part)) part,
  ];
  if (foreign.isNotEmpty) {
    return Failed([
      for (final part in foreign)
        EngineIssue(
          code: IssueCode.foreignPartTouched,
          part: part,
          detail: 'format ${format.id.name} does not own this part',
        ),
    ]);
  }

  final blockers = checkPackage(package, gateFor: format.gateFor);
  if (blockers.isNotEmpty) return Failed(blockers);

  final built = package.build();
  if (built case Failed(:final issues)) return Failed(issues);
  final outputBytes = (built as Ok<Uint8List>).value;

  // البند ٧ من بوابة التحقّق (`02` §9): الأرشيف يُفتح ويُقرأ بالكامل بعد
  // بنائه، مع التحقّق من CRC لكل جزء قبل تسليمه للكتابة.
  final verified = DocumentPackage.open(outputBytes);
  if (verified case Failed(:final issues)) return Failed(issues);

  return Ok(
    RestyleOutcome(bytes: outputBytes, report: report, format: format.id),
    warnings: [
      ...applied.issues.where((i) => i.severity == IssueSeverity.warning),
    ],
  );
}
