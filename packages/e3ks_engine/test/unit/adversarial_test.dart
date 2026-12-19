import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:e3ks_engine/src/format/pdf/pdf_parser.dart';
import 'package:test/test.dart';

/// اختبارات إجهاد عدائية بملفّات غريبة ومعطوبة ومُعاد تسميتها عبر كل الصيغ
/// (PDF، DOCX، PPTX، وبقايا عشوائية) للتحقّق من عدم وجود استثناءات فالتة
/// ولا إتلاف صامت للمخرجات.
void main() {
  group('ملفّات معطوبة وغريبة ومتنكّرة — بلا استثناءات فالتة', () {
    final weirdInputs = <String, Uint8List>{
      'ملف فارغ (0 بايت)': Uint8List(0),
      'بايت واحد': Uint8List.fromList([0x00]),
      'نص عادي': Uint8List.fromList(utf8.encode('hello world not a doc')),
      'ترويسة PDF بلا جسم': Uint8List.fromList(utf8.encode('%PDF-1.7\n')),
      'PDF مبتور بعد startxref': Uint8List.fromList(
        utf8.encode(
          '%PDF-1.4\n1 0 obj\n<< >>\nendobj\nstartxref\n999999\n%%EOF',
        ),
      ),
      'PDF بـstartxref سالب/نصي': Uint8List.fromList(
        utf8.encode('%PDF-1.4\nstartxref\nabc\n%%EOF'),
      ),
      'PDF بـxref مكسور': Uint8List.fromList(
        utf8.encode(
          '%PDF-1.4\nxref\n0 1\n0000000000 65535 f \ntrailer\n<< /Size 1 >>\nstartxref\n9\n%%EOF',
        ),
      ),
      'ZIP مبتور': Uint8List.fromList([
        0x50,
        0x4B,
        0x03,
        0x04,
        0x14,
        0x00,
        0xFF,
      ]),
      'ZIP فارغ بلا أجزاء': _makeZip({}),
      'ZIP بلا [Content_Types].xml': _makeZip({'hello.txt': utf8.encode('hi')}),
      'ZIP بـ[Content_Types].xml غير صالح UTF-8': _makeZip({
        '[Content_Types].xml': [0xFF, 0xFE, 0x00, 0x80, 0xC0, 0xAF],
      }),
      'DOCX بـdocument.xml غير صالح UTF-8': _makeZip({
        '[Content_Types].xml': utf8.encode(
          '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
        ),
        'word/document.xml': [0xFF, 0xFE, 0xC3, 0x28, 0xA0, 0xA1],
      }),
      'DOCX بـXML معطوب (وسم غير مغلق)': _makeZip({
        '[Content_Types].xml': utf8.encode(
          '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
        ),
        'word/document.xml': utf8.encode(
          '<w:document><w:body><w:p><w:r>broken',
        ),
      }),
      'PPTX بشريحة معطوبة XML وUTF-8': _makeZip({
        '[Content_Types].xml': utf8.encode(
          '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
          '</Types>',
        ),
        'ppt/presentation.xml': utf8.encode('<p:presentation/>'),
        'ppt/slides/slide1.xml': [0xFF, 0xFE, 0x80],
      }),
      'ZIP يحتوي %PDF- داخل اسم ملف في أول ١٠٢٤ بايت': _makeZip({
        '[Content_Types].xml': utf8.encode(
          '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '</Types>',
        ),
        'word/media/%PDF-1.7-fake.bin': utf8.encode('%PDF-1.7 fake'),
        'word/document.xml': utf8.encode(
          '<?xml version="1.0" encoding="UTF-8"?>'
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body><w:p><w:r><w:rPr><w:color w:val="1F3864"/></w:rPr><w:t>Hello</w:t></w:r></w:p></w:body>'
          '</w:document>',
        ),
      }),
    };

    for (final entry in weirdInputs.entries) {
      test('لا استثناء فالت على: ${entry.key}', () {
        final bytes = entry.value;
        // يجب أن تعيد الثلاث عمليات EngineResult منضبطًا دون رمي استثناء أبدًا.
        expect(() => inspectBytes(bytes), returnsNormally);
        expect(() => previewBytes(bytes), returnsNormally);
        expect(
          () => restyle(
            bytes,
            StylePlan(
              colors: {
                HexColor.tryParse('1F3864')!: HexColor.tryParse('B03F27')!,
              },
            ),
          ),
          returnsNormally,
        );
      });
    }

    test('ZIP يضم %PDF- داخل اسمه يُعامَل كـDOCX لا PDF', () {
      final bytes =
          weirdInputs['ZIP يحتوي %PDF- داخل اسم ملف في أول ١٠٢٤ بايت']!;
      final preview = previewBytes(bytes);
      expect(preview, isA<Ok<PreviewOutcome>>());
      expect((preview as Ok<PreviewOutcome>).value.format, FormatId.docx);
    });
  });

  group('حالات حدّية خطيرة في محلّل وكاتب PDF', () {
    test('عنوان PDF يحتوي نص "/Encrypt" أو "/ByteRange" لا يُرفض خطأً', () {
      final pdf = _buildClassicPdf(
        contentStream: '0 0 1 rg 10 10 50 50 re f\n',
        infoDict:
            '<< /Title (Guide to /Encrypt and /ByteRange in PDF) /Author (/Type /Sig) >>',
      );
      final inspected = inspectBytes(pdf);
      expect(inspected, isA<Ok<InspectionReport>>());
      expect(
        (inspected as Ok<InspectionReport>).value.colors.map(
          (c) => c.color.value,
        ),
        contains('#0000FF'),
      );
    });

    test(
      'تدفّق محتوى معطوب ينتهي بـ"[" أو "<<" أو "ID" بلا إغلاق لا ينهار',
      () {
        for (final stream in [
          '0 0 1 rg [',
          '0 0 1 rg <<',
          '0 0 1 rg <<<',
          '0 0 1 rg (unclosed \\',
          '0 0 1 rg BI /W 1 ID \x01\x02',
        ]) {
          final pdf = _buildClassicPdf(contentStream: stream);
          final res = inspectBytes(pdf);
          expect(res, isA<Ok<InspectionReport>>(), reason: 'stream=$stream');
        }
      },
    );

    test(
      'صورة مضمّنة BI...ID...EI تحتوي "1 0 0 rg" داخل البايتات الخام لا تُمسّ',
      () {
        final stream =
            '0 0 1 rg\n'
            'BI /W 2 /H 2 /BPC 8 /CS /G ID 1 0 0 rg 0 0 1 rg EI\n'
            '0 0 1 rg 10 10 20 20 re f\n';
        final pdf = _buildClassicPdf(contentStream: stream);
        final plan = StylePlan(
          colors: {
            HexColor.tryParse('0000FF')!: HexColor.tryParse('00FF00')!,
            HexColor.tryParse('FF0000')!: HexColor.tryParse('FFFF00')!,
          },
        );
        final out = restyle(pdf, plan);
        expect(out, isA<Ok<RestyleOutcome>>());
        final outcome = (out as Ok<RestyleOutcome>).value;
        // فقط الأمران الحقيقيان لـ0000FF يُبدّلان، وما داخل ID..EI يبقى سليمًا!
        expect(
          outcome.report.colorReplacements[HexColor.tryParse('0000FF')!],
          2,
        );
        expect(
          outcome.report.colorReplacements[HexColor.tryParse('FF0000')!],
          isNull,
        );

        final doc = (PdfDocument.open(outcome.bytes) as Ok<PdfDocument>).value;
        final decoded = latin1.decode(doc.decodeStream(4)!);
        expect(decoded, contains('ID 1 0 0 rg 0 0 1 rg EI'));
      },
    );

    test('تعليقات % وسلاسل متداخلة ((1 0 0 rg)) لا تُبدَّل خطأً', () {
      final stream =
          '% 1 0 0 rg comment\n'
          'BT /F1 12 Tf 1 0 0 rg ((1 0 0 rg)) Tj ET\n';
      final pdf = _buildClassicPdf(contentStream: stream);
      final out = restyle(
        pdf,
        StylePlan(
          colors: {HexColor.tryParse('FF0000')!: HexColor.tryParse('008000')!},
        ),
      );
      expect(out, isA<Ok<RestyleOutcome>>());
      final outcome = (out as Ok<RestyleOutcome>).value;
      expect(outcome.report.colorReplacements[HexColor.tryParse('FF0000')!], 1);
      final doc = (PdfDocument.open(outcome.bytes) as Ok<PdfDocument>).value;
      final decoded = latin1.decode(doc.decodeStream(4)!);
      expect(decoded, contains('% 1 0 0 rg comment'));
      expect(decoded, contains('((1 0 0 rg)) Tj'));
    });

    test(
      'حفظ فضاء اللون (cs) بعد تبديل sc في فضاء Gray/CMYK دون كسر أوامر sc اللاحقة',
      () {
        // في فضاء رمادي (1 مكوّن): نبدّل 0.2 sc (#333333 -> #FF0000) ونترك 0.8 sc (#CCCCCC) بلا تبديل.
        // تبديل الأولى إلى `1 0 0 rg` يغيّر الفضاء الجاري إلى DeviceRGB، فلا بدّ
        // أن يستعيد المعيد كتابة التدفّق `/CsG cs` قبل `0.8 sc` وإلا فسد الأمر الثاني!
        final stream =
            '/CsG cs\n0.2 sc 0 0 50 50 re f\n0.8 sc 60 0 50 50 re f\n';
        final pdf = _buildClassicPdf(
          contentStream: stream,
          extraResources: '/ColorSpace << /CsG /DeviceGray >>',
        );
        final out = restyle(
          pdf,
          StylePlan(
            colors: {
              HexColor.tryParse('333333')!: HexColor.tryParse('FF0000')!,
            },
          ),
        );
        expect(out, isA<Ok<RestyleOutcome>>());
        final outcome = (out as Ok<RestyleOutcome>).value;

        // يجب أن يبقى `#CCCCCC` مقروءًا بصحة تامة عند إعادة فحص المخرج!
        final reInspected = inspectBytes(outcome.bytes);
        expect(reInspected, isA<Ok<InspectionReport>>());
        final hexes = (reInspected as Ok<InspectionReport>).value.colors
            .map((c) => c.color.value)
            .toSet();
        expect(hexes, containsAll(['#FF0000', '#CCCCCC']));
        expect(hexes, isNot(contains('#333333')));

        final doc = (PdfDocument.open(outcome.bytes) as Ok<PdfDocument>).value;
        final decoded = latin1.decode(doc.decodeStream(4)!);
        expect(decoded, contains('/CsG cs 0.8 sc'));
      },
    );

    test(
      'تبديل متسلسل مرّتين وثلاثًا (Chained Incremental Updates) يحافظ على الأصل والنتيجة',
      () {
        final original = _buildClassicPdf(
          contentStream: '0.1216 0.2196 0.3922 rg 10 10 100 40 re f\n',
        );
        final c1 = HexColor.tryParse('1F3864')!;
        final c2 = HexColor.tryParse('B03F27')!;
        final c3 = HexColor.tryParse('00635D')!;

        final step1 =
            (restyle(original, StylePlan(colors: {c1: c2}))
                    as Ok<RestyleOutcome>)
                .value;
        expect(step1.bytes.sublist(0, original.length), original);

        final step2 =
            (restyle(step1.bytes, StylePlan(colors: {c2: c3}))
                    as Ok<RestyleOutcome>)
                .value;
        expect(step2.bytes.sublist(0, step1.bytes.length), step1.bytes);
        expect(step2.bytes.sublist(0, original.length), original);

        final inspected =
            (inspectBytes(step2.bytes) as Ok<InspectionReport>).value;
        expect(inspected.colors.map((c) => c.color.value), equals(['#00635D']));
      },
    );

    test('تبديل متسلسل مرّتين على XRef Stream PDF (PDF 1.5+)', () {
      final original = _buildXrefStreamPdf('0 0 1 rg 0 0 80 40 re f\n');
      final blue = HexColor.tryParse('0000FF')!;
      final red = HexColor.tryParse('FF0000')!;
      final teal = HexColor.tryParse('008080')!;

      final r1 =
          (restyle(original, StylePlan(colors: {blue: red}))
                  as Ok<RestyleOutcome>)
              .value;
      final r2 =
          (restyle(r1.bytes, StylePlan(colors: {red: teal}))
                  as Ok<RestyleOutcome>)
              .value;

      expect(r2.bytes.sublist(0, original.length), original);
      final inspected = (inspectBytes(r2.bytes) as Ok<InspectionReport>).value;
      expect(inspected.colors.map((c) => c.color.value), equals(['#008080']));
    });

    test(
      'Form XObject بقاموس فرعي متداخل يحتوي /Filter لا يفقد مفاتيحه عند إعادة الكتابة',
      () {
        final pdf = _buildClassicPdfWithFormXObject();
        final out = restyle(
          pdf,
          StylePlan(
            colors: {
              HexColor.tryParse('0000FF')!: HexColor.tryParse('B03F27')!,
            },
          ),
        );
        expect(out, isA<Ok<RestyleOutcome>>());
        final outcome = (out as Ok<RestyleOutcome>).value;
        expect(
          outcome.report.colorReplacements[HexColor.tryParse('0000FF')!],
          1,
        );
        final doc = (PdfDocument.open(outcome.bytes) as Ok<PdfDocument>).value;
        final formObj = doc.objects[5]!;
        expect(formObj.dictText, contains('/Subtype /Form'));
        expect(formObj.dictText, contains('/BBox [0 0 100 50]'));
        // القاموس الداخلي داخل /Resources لا بد أن يبقى كما هو بلا حذف لمفاتيحه!
        expect(formObj.dictText, contains('/Filter /KeepMe'));
        final re = (inspectBytes(outcome.bytes) as Ok<InspectionReport>).value;
        expect(re.colors.map((c) => c.color.value), equals(['#B03F27']));
      },
    );

    test('تدفّق بـ/Length غير مباشر (9 0 R) يُفكّ ويُبدّل بسلام', () {
      final pdf = _buildClassicPdfWithIndirectLength(
        '0 0 1 rg 10 10 40 40 re f\n',
      );
      final inspected = inspectBytes(pdf);
      expect(inspected, isA<Ok<InspectionReport>>());
      expect(
        (inspected as Ok<InspectionReport>).value.colors.map(
          (c) => c.color.value,
        ),
        contains('#0000FF'),
      );
      final out = restyle(
        pdf,
        StylePlan(
          colors: {HexColor.tryParse('0000FF')!: HexColor.tryParse('112233')!},
        ),
      );
      expect(out, isA<Ok<RestyleOutcome>>());
      final re =
          (inspectBytes((out as Ok<RestyleOutcome>).value.bytes)
                  as Ok<InspectionReport>)
              .value;
      expect(re.colors.map((c) => c.color.value), equals(['#112233']));
    });

    test('صفحة مدوَّرة (/Rotate 90) تعكس أبعاد المعاينة بصحة', () {
      final pdf = _buildClassicPdf(
        contentStream: '0 0 1 rg 0 0 50 50 re f\n',
        extraPageDict: '/Rotate 90',
      );
      final preview = (previewBytes(pdf) as Ok<PreviewOutcome>).value.preview;
      final geom = preview.sections.first.pages.first.geometry;
      // MediaBox [0 0 595 842] + Rotate 90 => width 842, height 595
      expect(geom.widthPt, closeTo(842, 0.5));
      expect(geom.heightPt, closeTo(595, 0.5));
    });

    test('حلقة دائرية في شجرة /Pages لا تسبب تعليقًا أو StackOverflow', () {
      final pdf = _buildCyclicPagesPdf();
      final res = inspectBytes(pdf);
      expect(res, isA<Failed<InspectionReport>>());
      expect(
        (res as Failed<InspectionReport>).issues.first.code,
        IssueCode.malformedPdf,
      );
    });

    test('PDF هجين (Hybrid-Reference مع /XRefStm) يُقرأ بسلام', () {
      final pdf = _buildHybridPdf('0 0 1 rg 0 0 40 40 re f\n');
      final res = inspectBytes(pdf);
      expect(res, isA<Ok<InspectionReport>>());
      expect(
        (res as Ok<InspectionReport>).value.colors.map((c) => c.color.value),
        contains('#0000FF'),
      );
    });

    test(
      'أوامر PDF متلاصقة بلا مسافات (0 0 1 rg/F1 12 Tf) ومصفوفة /Contents متعدّدة',
      () {
        const s1 = '0 0 1 rg/F1 12 Tf(Hi)Tj\n';
        const s2 =
            '/CsK CS 0 1 1 0 SC 0 0 10 10 re S 0 0 1 0 SC 20 0 10 10 re S\n';
        final pdf = _assembleClassicPdf({
          1: '<< /Type /Catalog /Pages 2 0 R >>',
          2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
          3:
              '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
              '/Resources << /ColorSpace << /CsK /DeviceCMYK >> >> '
              '/Contents [4 0 R 5 0 R] >>',
          4: '<< /Length ${s1.length} >>\nstream\n$s1\nendstream',
          5: '<< /Length ${s2.length} >>\nstream\n$s2\nendstream',
        });
        final out = restyle(
          pdf,
          StylePlan(
            colors: {
              HexColor.tryParse('0000FF')!: HexColor.tryParse('112233')!,
              HexColor.tryParse('FF0000')!: HexColor.tryParse('00AA55')!,
            },
          ),
        );
        expect(out, isA<Ok<RestyleOutcome>>());
        final outcome = (out as Ok<RestyleOutcome>).value;
        final re = (inspectBytes(outcome.bytes) as Ok<InspectionReport>).value;
        final hexes = re.colors.map((c) => c.color.value).toSet();
        // #0000FF -> #112233، CMYK(0,1,1,0)=#FF0000 -> #00AA55، CMYK(0,0,1,0)=#FFFF00 محفوظًا!
        expect(hexes, containsAll(['#112233', '#00AA55', '#FFFF00']));
      },
    );

    test(
      'معرّفات محارف CMap المقتطعة (!"#\$%&) لا تُعرض عيّنة نصّ مشوَّهة',
      () {
        final pdf = _buildClassicPdf(
          contentStream:
              r'BT /F1 12 Tf 0 0 1 rg (!"#$%&) Tj ET'
              '\n',
        );
        final inspected = (inspectBytes(pdf) as Ok<InspectionReport>).value;
        expect(inspected.colors.first.samples, isEmpty);
      },
    );

    test(
      'DOCX معطوب XML يُرفض صراحةً عند التحويل (malformedXml) ولا يُخرج ملفًا مكسورًا',
      () {
        final brokenDocx = _makeZip({
          '[Content_Types].xml': utf8.encode(
            '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
            '</Types>',
          ),
          'word/document.xml': utf8.encode('<w:document><w:body><w:p>unclosed'),
        });
        final res = restyle(
          brokenDocx,
          StylePlan(
            colors: {
              HexColor.tryParse('1F3864')!: HexColor.tryParse('B03F27')!,
            },
          ),
        );
        expect(res, isA<Failed<RestyleOutcome>>());
        expect(
          (res as Failed<RestyleOutcome>).issues.first.code,
          IssueCode.malformedXml,
        );
      },
    );
  });
}

// ── أدوات بناء ملفات اختبار عدائية ──────────────────────────────────

Uint8List _makeZip(Map<String, List<int>> files) {
  final archive = Archive();
  for (final e in files.entries) {
    archive.add(ArchiveFile.bytes(e.key, Uint8List.fromList(e.value)));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

Uint8List _buildClassicPdf({
  required String contentStream,
  String extraResources = '',
  String extraPageDict = '',
  String? infoDict,
}) {
  final streamBytes = latin1.encode(contentStream);
  final objs = <int, String>{
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3:
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] $extraPageDict '
        '/Resources << $extraResources >> /Contents 4 0 R >>',
    4: '<< /Length ${streamBytes.length} >>\nstream\n$contentStream\nendstream',
  };
  if (infoDict != null) objs[5] = infoDict;
  return _assembleClassicPdf(objs, infoRef: infoDict != null ? '5 0 R' : null);
}

Uint8List _buildClassicPdfWithFormXObject() {
  const pageStream = '/Fm1 Do\n';
  const formStream = '0 0 1 rg 0 0 80 40 re f\n';
  final objs = <int, String>{
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3:
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /XObject << /Fm1 5 0 R >> >> /Contents 4 0 R >>',
    4: '<< /Length ${pageStream.length} >>\nstream\n$pageStream\nendstream',
    5:
        '<< /Type /XObject /Subtype /Form /BBox [0 0 100 50] '
        '/Resources << /Ext << /Filter /KeepMe >> >> '
        '/Length ${formStream.length} >>\nstream\n$formStream\nendstream',
  };
  return _assembleClassicPdf(objs);
}

Uint8List _buildClassicPdfWithIndirectLength(String contentStream) {
  final streamBytes = latin1.encode(contentStream);
  final objs = <int, String>{
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>',
    4: '<< /Length 5 0 R >>\nstream\n$contentStream\nendstream',
    5: '${streamBytes.length}',
  };
  return _assembleClassicPdf(objs);
}

Uint8List _buildCyclicPagesPdf() {
  final objs = <int, String>{
    1: '<< /Type /Catalog /Pages 2 0 R >>',
    2: '<< /Type /Pages /Kids [2 0 R] /Count 1 >>',
  };
  return _assembleClassicPdf(objs);
}

Uint8List _assembleClassicPdf(Map<int, String> objs, {String? infoRef}) {
  final out = BytesBuilder();
  out.add(latin1.encode('%PDF-1.4\n'));
  final offsets = <int, int>{};
  final maxId = objs.keys.reduce((a, b) => a > b ? a : b);
  for (var id = 1; id <= maxId; id++) {
    final body = objs[id];
    if (body == null) continue;
    offsets[id] = out.length;
    out.add(latin1.encode('$id 0 obj\n$body\nendobj\n'));
  }
  final xrefPos = out.length;
  out.add(latin1.encode('xref\n0 ${maxId + 1}\n0000000000 65535 f \n'));
  for (var id = 1; id <= maxId; id++) {
    final off = offsets[id];
    if (off == null) {
      out.add(latin1.encode('0000000000 65535 f \n'));
    } else {
      out.add(latin1.encode('${off.toString().padLeft(10, '0')} 00000 n \n'));
    }
  }
  final info = infoRef != null ? ' /Info $infoRef' : '';
  out.add(
    latin1.encode(
      'trailer\n<< /Size ${maxId + 1} /Root 1 0 R$info >>\n'
      'startxref\n$xrefPos\n%%EOF\n',
    ),
  );
  return out.takeBytes();
}

Uint8List _buildXrefStreamPdf(String contentStream) {
  final out = BytesBuilder();
  out.add(latin1.encode('%PDF-1.5\n'));
  final compressed = Uint8List.fromList(
    ZLibEncoder().encode(latin1.encode(contentStream)),
  );

  final offsets = <int, int>{};
  void writeObj(int id, String body) {
    offsets[id] = out.length;
    out.add(latin1.encode('$id 0 obj\n$body\nendobj\n'));
  }

  writeObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  writeObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  writeObj(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>',
  );
  offsets[4] = out.length;
  out.add(
    latin1.encode(
      '4 0 obj\n<< /Filter /FlateDecode /Length ${compressed.length} >>\nstream\n',
    ),
  );
  out.add(compressed);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  final xrefOffset = out.length;
  offsets[5] = xrefOffset;
  final rows = BytesBuilder();
  void addRow(int t, int f2, int f3) {
    rows.add([
      t,
      (f2 >> 24) & 0xFF,
      (f2 >> 16) & 0xFF,
      (f2 >> 8) & 0xFF,
      f2 & 0xFF,
      (f3 >> 8) & 0xFF,
      f3 & 0xFF,
    ]);
  }

  addRow(0, 0, 65535);
  for (var id = 1; id <= 5; id++) {
    addRow(1, offsets[id]!, 0);
  }
  final xrefData = Uint8List.fromList(ZLibEncoder().encode(rows.takeBytes()));
  out.add(
    latin1.encode(
      '5 0 obj\n<< /Type /XRef /Size 6 /Root 1 0 R /W [1 4 2] '
      '/Filter /FlateDecode /Length ${xrefData.length} >>\nstream\n',
    ),
  );
  out.add(xrefData);
  out.add(
    latin1.encode('\nendstream\nendobj\nstartxref\n$xrefOffset\n%%EOF\n'),
  );
  return out.takeBytes();
}

/// يبني PDF هجينًا (classic xref + /XRefStm يشير لتدفّق XRef يحمل ObjStm فيه الصفحة).
Uint8List _buildHybridPdf(String contentStream) {
  final out = BytesBuilder();
  out.add(latin1.encode('%PDF-1.5\n'));
  final offsets = <int, int>{};

  void writeObj(int id, String body) {
    offsets[id] = out.length;
    out.add(latin1.encode('$id 0 obj\n$body\nendobj\n'));
  }

  writeObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  writeObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  final streamBytes = latin1.encode(contentStream);
  offsets[4] = out.length;
  out.add(
    latin1.encode(
      '4 0 obj\n<< /Length ${streamBytes.length} >>\nstream\n$contentStream\nendstream\nendobj\n',
    ),
  );

  // كائن 3 (الصفحة) داخل ObjStm (كائن 5) لا يظهر إلا عبر /XRefStm (كائن 6)!
  const pageDict =
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>';
  const objStmHeader = '3 0 ';
  final objStmRaw = Uint8List.fromList(
    ZLibEncoder().encode(latin1.encode('$objStmHeader$pageDict')),
  );
  offsets[5] = out.length;
  out.add(
    latin1.encode(
      '5 0 obj\n<< /Type /ObjStm /N 1 /First ${objStmHeader.length} '
      '/Filter /FlateDecode /Length ${objStmRaw.length} >>\nstream\n',
    ),
  );
  out.add(objStmRaw);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // XRefStm (كائن 6) يسجّل الكائن 3 داخل ObjStm 5 والكائن 5 نفسه.
  final xrefStmOffset = out.length;
  final rows = BytesBuilder()
    // obj 3: type 2, in objStm 5, index 0
    ..add([2, 0, 0, 0, 5, 0, 0])
    // obj 5: type 1, offset
    ..add([
      1,
      (offsets[5]! >> 24) & 0xFF,
      (offsets[5]! >> 16) & 0xFF,
      (offsets[5]! >> 8) & 0xFF,
      offsets[5]! & 0xFF,
      0,
      0,
    ]);
  final xrefStmRaw = Uint8List.fromList(ZLibEncoder().encode(rows.takeBytes()));
  out.add(
    latin1.encode(
      '6 0 obj\n<< /Type /XRef /Size 7 /W [1 4 2] /Index [3 1 5 1] '
      '/Filter /FlateDecode /Length ${xrefStmRaw.length} >>\nstream\n',
    ),
  );
  out.add(xrefStmRaw);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // جدول xref التقليدي (لا يعرف الكائن 3؛ يشير إلى 6 عبر /XRefStm).
  final xrefOffset = out.length;
  out.add(latin1.encode('xref\n0 3\n0000000000 65535 f \n'));
  out.add(
    latin1.encode('${offsets[1]!.toString().padLeft(10, '0')} 00000 n \n'),
  );
  out.add(
    latin1.encode('${offsets[2]!.toString().padLeft(10, '0')} 00000 n \n'),
  );
  out.add(latin1.encode('4 1\n'));
  out.add(
    latin1.encode('${offsets[4]!.toString().padLeft(10, '0')} 00000 n \n'),
  );
  out.add(
    latin1.encode(
      'trailer\n<< /Size 7 /Root 1 0 R /XRefStm $xrefStmOffset >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    ),
  );
  return out.takeBytes();
}
