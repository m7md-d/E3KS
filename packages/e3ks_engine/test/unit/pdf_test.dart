/// اختبارات دعم PDF الجزئي (ADR 0007):
/// - الفحص والتبديل للألوان (RGB / Gray / CMYK / ICCBased `scn` / Form XObject).
/// - الأمانة البايتية عبر التحديث التزايدي (classic xref و XRef Stream + ObjStm).
/// - بوابة الرفض الصريح للملفّ المشفّر والموقّع رقميًا والتالف.
/// - المعاينة بمقاس `/MediaBox` الحقيقي وتبديل الألوان الحيّ فيها.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:test/test.dart';

/// يبني ملف PDF صالحًا بجدول `xref` تقليدي وتدفّق مضغوط بـ`FlateDecode`.
Uint8List _buildClassicPdf({
  required String contentStream,
  String extraTrailer = '',
  String extraObject = '',
  String mediaBox = '[0 0 612 792]',
}) {
  final compressed = Uint8List.fromList(
    ZLibEncoder().encode(latin1.encode(contentStream)),
  );

  final out = BytesBuilder(copy: false);
  final offsets = <int, int>{};

  void addObj(int id, String body, {Uint8List? stream}) {
    offsets[id] = out.length;
    if (stream == null) {
      out.add(latin1.encode('$id 0 obj\n$body\nendobj\n'));
    } else {
      out.add(latin1.encode('$id 0 obj\n$body\nstream\n'));
      out.add(stream);
      out.add(latin1.encode('\nendstream\nendobj\n'));
    }
  }

  out.add(latin1.encode('%PDF-1.4\n'));
  addObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  addObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  addObj(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox $mediaBox '
    '/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>',
  );
  addObj(
    4,
    '<< /Filter /FlateDecode /Length ${compressed.length} >>',
    stream: compressed,
  );
  addObj(5, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  var size = 6;
  if (extraObject.isNotEmpty) {
    addObj(6, extraObject);
    size = 7;
  }

  final xrefOffset = out.length;
  out.add(latin1.encode('xref\n0 $size\n0000000000 65535 f \n'));
  for (var i = 1; i < size; i++) {
    out.add(
      latin1.encode('${offsets[i]!.toString().padLeft(10, '0')} 00000 n \n'),
    );
  }
  out.add(
    latin1.encode(
      'trailer\n<< /Size $size /Root 1 0 R $extraTrailer >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    ),
  );
  return out.takeBytes();
}

/// يبني ملف PDF 1.5+ حديثًا بـ`/Type /XRef` Stream و`/Type /ObjStm`
/// و`Form XObject` وفضاء لون `/ICCBased`.
Uint8List _buildModernXrefStreamPdf({
  required String pageStream,
  required String formStream,
}) {
  final out = BytesBuilder(copy: false);
  final offsets = <int, int>{};
  final compressedPage = Uint8List.fromList(
    ZLibEncoder().encode(latin1.encode(pageStream)),
  );
  final compressedForm = Uint8List.fromList(
    ZLibEncoder().encode(latin1.encode(formStream)),
  );

  // نضع الكائنات 1 و2 و3 داخل Object Stream (كائن 7) مثل Word وChrome!
  const obj1 = '<< /Type /Catalog /Pages 2 0 R >>';
  const obj2 = '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  const obj3 =
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 960 540] '
      '/Resources << /ColorSpace << /CS1 [/ICCBased 6 0 R] >> '
      '/XObject << /Fm1 5 0 R >> >> /Contents 4 0 R >>';
  final header = '1 0 2 ${obj1.length + 1} 3 ${obj1.length + obj2.length + 2} ';
  final objStmRaw = latin1.encode('$header$obj1\n$obj2\n$obj3');
  final objStmCompressed = Uint8List.fromList(ZLibEncoder().encode(objStmRaw));

  out.add(latin1.encode('%PDF-1.7\n'));

  // كائن 4: محتوى الصفحة
  offsets[4] = out.length;
  out.add(
    latin1.encode(
      '4 0 obj\n<< /Filter /FlateDecode /Length ${compressedPage.length} >>\nstream\n',
    ),
  );
  out.add(compressedPage);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // كائن 5: Form XObject
  offsets[5] = out.length;
  out.add(
    latin1.encode(
      '5 0 obj\n<< /Type /XObject /Subtype /Form /BBox [0 0 200 100] '
      '/Filter /FlateDecode /Length ${compressedForm.length} >>\nstream\n',
    ),
  );
  out.add(compressedForm);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // كائن 6: ملف تعريف ICC (ثلاث قنوات N=3)
  offsets[6] = out.length;
  final dummyIcc = Uint8List.fromList([0, 1, 2, 3]);
  out.add(
    latin1.encode('6 0 obj\n<< /N 3 /Length ${dummyIcc.length} >>\nstream\n'),
  );
  out.add(dummyIcc);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // كائن 7: ObjStm يضم الكائنات 1، 2، 3
  offsets[7] = out.length;
  out.add(
    latin1.encode(
      '7 0 obj\n<< /Type /ObjStm /N 3 /First ${header.length} '
      '/Filter /FlateDecode /Length ${objStmCompressed.length} >>\nstream\n',
    ),
  );
  out.add(objStmCompressed);
  out.add(latin1.encode('\nendstream\nendobj\n'));

  // كائن 8: XRef Stream
  final xrefOffset = out.length;
  offsets[8] = xrefOffset;
  final xrefData = BytesBuilder(copy: false);
  Uint8List row(int type, int f2, int f3) => Uint8List.fromList([
    type,
    (f2 >> 24) & 0xFF,
    (f2 >> 16) & 0xFF,
    (f2 >> 8) & 0xFF,
    f2 & 0xFF,
    (f3 >> 8) & 0xFF,
    f3 & 0xFF,
  ]);
  xrefData.add(row(0, 0, 65535)); // 0
  xrefData.add(row(2, 7, 0)); // 1 in ObjStm 7 idx 0
  xrefData.add(row(2, 7, 1)); // 2 in ObjStm 7 idx 1
  xrefData.add(row(2, 7, 2)); // 3 in ObjStm 7 idx 2
  xrefData.add(row(1, offsets[4]!, 0)); // 4
  xrefData.add(row(1, offsets[5]!, 0)); // 5
  xrefData.add(row(1, offsets[6]!, 0)); // 6
  xrefData.add(row(1, offsets[7]!, 0)); // 7
  xrefData.add(row(1, xrefOffset, 0)); // 8
  final xrefCompressed = Uint8List.fromList(
    ZLibEncoder().encode(xrefData.takeBytes()),
  );

  out.add(
    latin1.encode(
      '8 0 obj\n<< /Type /XRef /Size 9 /Root 1 0 R /W [1 4 2] '
      '/Filter /FlateDecode /Length ${xrefCompressed.length} >>\nstream\n',
    ),
  );
  out.add(xrefCompressed);
  out.add(latin1.encode('\nendstream\nendobj\n'));
  out.add(latin1.encode('startxref\n$xrefOffset\n%%EOF\n'));
  return out.takeBytes();
}

void main() {
  group('PDF الكلاسيكي (xref table)', () {
    final samplePdf = _buildClassicPdf(
      contentStream: '''
q
0.1216 0.2196 0.3922 rg
50 700 200 40 re f
0.251 0.251 0.251 RG
50 700 200 40 re S
BT
/F1 18 Tf
0.1216 0.2196 0.3922 rg
(Northwind Brand Guide) Tj
0.251 g
(Literal text with 0.1216 0.2196 0.3922 rg inside must stay untouched) Tj
ET
0 0.5 1 0 k
100 500 80 20 re f
Q
''',
    );

    test('الفحص يستخرج ألوان RGB وGray وCMYK بأدوارها وعيّناتها', () {
      final res = inspectBytes(samplePdf);
      expect(res, isA<Ok<InspectionReport>>());
      final report = (res as Ok<InspectionReport>).value;

      final hexes = {for (final c in report.colors) c.color.value: c};
      expect(hexes.keys, containsAll(['#1F3864', '#404040', '#FF8000']));
      expect(hexes['#1F3864']!.count, equals(2));
      expect(hexes['#1F3864']!.samples, contains('Northwind Brand Guide'));
      expect(hexes['#404040']!.count, equals(2)); // stroke + gray fill
      expect(report.fonts, isEmpty);
      expect(report.scannedParts, equals(['pdf/page-1']));
    });

    test('خطة فارغة تُرجع بايتات المصدر بذاتها بلا تعديل', () {
      final res = restyle(samplePdf, const StylePlan());
      expect(res, isA<Ok<RestyleOutcome>>());
      final out = (res as Ok<RestyleOutcome>).value;
      expect(out.format, equals(FormatId.pdf));
      expect(out.bytes, equals(samplePdf));
      expect(out.report.changedNothing, isTrue);
    });

    test('تبديل الألوان يحفظ المصدر بايتًا ببايت ويحمي السلاسل النصّية', () {
      final plan = StylePlan(
        colors: {
          HexColor.tryParse('1F3864')!: HexColor.tryParse('B03F27')!,
          HexColor.tryParse('404040')!: HexColor.tryParse('00635D')!,
          HexColor.tryParse('123456')!: HexColor.tryParse('654321')!,
        },
      );

      final res = restyle(samplePdf, plan);
      expect(res, isA<Ok<RestyleOutcome>>());
      final out = (res as Ok<RestyleOutcome>).value;
      expect(out.format, equals(FormatId.pdf));
      expect(out.report.totalColorReplacements, equals(4));
      expect(
        out.report.unmatchedColors,
        equals({HexColor.tryParse('123456')!}),
      );

      // الأمانة البايتية للتحديث التزايدي: بادئة المصدر لم يُمسّ منها بايت.
      expect(out.bytes.sublist(0, samplePdf.length), equals(samplePdf));

      // إعادة الفحص على المخرج تثبت استبدال الألوان وبقاء السلسلة النصّية سليمة.
      final after = (inspectBytes(out.bytes) as Ok<InspectionReport>).value;
      final afterHexes = {for (final c in after.colors) c.color.value: c};
      expect(afterHexes.keys, containsAll(['#B03F27', '#00635D', '#FF8000']));
      expect(afterHexes.keys, isNot(contains('#1F3864')));
      expect(afterHexes.keys, isNot(contains('#404040')));
      expect(
        afterHexes['#00635D']!.samples,
        contains(
          'Literal text with 0.1216 0.2196 0.3922 rg inside must stay …',
        ),
      );
    });

    test('المعاينة تقرأ مقاس الصفحة الحقيقي وتدعم restylePreview', () {
      final res = previewBytes(samplePdf);
      expect(res, isA<Ok<PreviewOutcome>>());
      final outcome = (res as Ok<PreviewOutcome>).value;
      expect(outcome.format, equals(FormatId.pdf));
      expect(outcome.preview.pageCount, equals(1));
      final page = outcome.preview.sections.first.pages.first;
      expect(page.geometry.widthPt, closeTo(612, 0.1));
      expect(page.geometry.heightPt, closeTo(792, 0.1));
      expect(page.blocks, isNotEmpty);

      final restyled = restylePreview(
        outcome.preview,
        StylePlan(
          colors: {HexColor.tryParse('1F3864')!: HexColor.tryParse('B03F27')!},
        ),
      );
      final shapeFills = restyled.sections.first.pages.first.blocks
          .whereType<ShapeBlock>()
          .map((b) => b.fill?.value)
          .toList();
      expect(shapeFills, contains('#B03F27'));
    });

    test(
      'المعاينة لا ترسم غطاءً أبيض فوق الصفحة ولا تحوّل الحدود الفارغة إلى تعبئة مصمتة',
      () {
        final trapPdf = _buildClassicPdf(
          contentStream: '''
1 1 1 rg 0 0 612 792 re f
0.8 0.8 0.8 RG 20 20 572 752 re S
q 0.25 0 0 0.25 0 0 cm 0.1216 0.2196 0.3922 rg 160 2800 2000 320 re f Q
BT /F1 18 Tf 1 1 1 rg 60 720 Td (Visible Title) Tj ET
0.7725 0.3529 0.0667 rg 40 460 500 140 re f
1 1 1 rg 60 480 200 100 re f
BT /F1 14 Tf 0.1216 0.2196 0.3922 rg 75 530 Td (Card Text) Tj ET
''',
        );

        final outcome = (previewBytes(trapPdf) as Ok<PreviewOutcome>).value;
        final page = outcome.preview.sections.first.pages.first;
        final blocks = page.blocks.whereType<ShapeBlock>().toList();

        // ١ — لا يوجد أي مستطيل أبيض بملء الصفحة يغطّي المحتوى.
        expect(
          blocks.any(
            (b) =>
                b.fill?.value == '#FFFFFF' &&
                (b.frame?.widthPt ?? 0) > 500 &&
                (b.frame?.heightPt ?? 0) > 500,
          ),
          isFalse,
        );
        // ٢ — الإطار الفارغ (#CCCCCC بـ re S) لم يُحوَّل إلى تعبئة مصمتة.
        expect(blocks.any((b) => b.fill?.value == '#CCCCCC'), isFalse);
        // ٣ — البنر الكحلي يسبق العنوان الأبيض في ترتيب الرسم (لا يغطّيه) وبأبعاد CTM الحقيقية.
        final bannerIdx = blocks.indexWhere((b) => b.fill?.value == '#1F3864');
        final titleIdx = blocks.indexWhere(
          (b) => b.paragraphs.any(
            (p) => p.runs.any((r) => r.text.contains('Visible Title')),
          ),
        );
        expect(bannerIdx, greaterThanOrEqualTo(0));
        expect(titleIdx, greaterThan(bannerIdx));
        expect(blocks[bannerIdx].frame!.widthPt, closeTo(500, 1.0));
        expect(blocks[bannerIdx].frame!.heightPt, closeTo(80, 1.0));
        // ٤ — البطاقة البيضاء الصغيرة فوق المستطيل البرتقالي محفوظة وتسبق نصّها.
        final cardIdx = blocks.indexWhere((b) => b.fill?.value == '#FFFFFF');
        final cardTextIdx = blocks.indexWhere(
          (b) => b.paragraphs.any(
            (p) => p.runs.any((r) => r.text.contains('Card Text')),
          ),
        );
        expect(cardIdx, greaterThan(0));
        expect(cardTextIdx, greaterThan(cardIdx));
      },
    );

    test(
      'صفحة بمسارات منحنية فقط (بلا مستطيلات أو نص) تعرض شرائط ألوانها بدل ورقة بيضاء',
      () {
        final curvesOnly = _buildClassicPdf(
          contentStream: '''
1 1 1 rg 0 0 612 792 re f
0.1216 0.2196 0.3922 rg 100 100 m 200 300 300 300 400 100 c f
''',
        );
        final outcome = (previewBytes(curvesOnly) as Ok<PreviewOutcome>).value;
        final page = outcome.preview.sections.first.pages.first;
        final fills = page.blocks
            .whereType<ParagraphBlock>()
            .map((b) => b.paragraph.fill?.value)
            .toList();
        expect(fills, contains('#1F3864'));
      },
    );
  });

  group('PDF 1.5+ الحديث (XRef Stream + ObjStm + Form XObject + ICCBased)', () {
    final modernPdf = _buildModernXrefStreamPdf(
      pageStream: '/CS1 cs 0.1216 0.2196 0.3922 scn 0 0 960 80 re f /Fm1 Do',
      formStream: '0.7725 0.3529 0.0667 rg 10 10 100 50 re f',
    );

    test('يفحص ويبدّل ألوان الصفحة وForm XObject مع تحديث XRef Stream', () {
      final before = (inspectBytes(modernPdf) as Ok<InspectionReport>).value;
      final beforeHexes = {for (final c in before.colors) c.color.value};
      expect(beforeHexes, containsAll(['#1F3864', '#C55A11']));

      final res = restyle(
        modernPdf,
        StylePlan(
          colors: {
            HexColor.tryParse('1F3864')!: HexColor.tryParse('00635D')!,
            HexColor.tryParse('C55A11')!: HexColor.tryParse('2E74B5')!,
          },
        ),
      );
      expect(res, isA<Ok<RestyleOutcome>>());
      final out = (res as Ok<RestyleOutcome>).value;
      expect(out.report.totalColorReplacements, equals(2));
      expect(
        out.report.changedParts,
        containsAll(['pdf/page-1', 'pdf/xobject-5']),
      );

      // التحقّق من التحديث بـXRef Stream لا بجدول xref تقليدي.
      final tail = latin1.decode(out.bytes.sublist(modernPdf.length));
      expect(tail, contains('/Type /XRef'));

      final after = (inspectBytes(out.bytes) as Ok<InspectionReport>).value;
      final afterHexes = {for (final c in after.colors) c.color.value};
      expect(afterHexes, equals({'#00635D', '#2E74B5'}));

      final prev = (previewBytes(out.bytes) as Ok<PreviewOutcome>).value;
      expect(
        prev.preview.sections.first.pages.first.geometry.isLandscape,
        isTrue,
      );
    });
  });

  group('بوابة الرفض الصريح للـPDF', () {
    test('يرفض ملف PDF المشفّر بـencryptedPdf', () {
      final encrypted = _buildClassicPdf(
        contentStream: '0 0 0 rg',
        extraTrailer: '/Encrypt 6 0 R',
        extraObject: '<< /Filter /Standard /V 2 /R 3 >>',
      );
      final res = restyle(encrypted, const StylePlan());
      expect(res, isA<Failed<RestyleOutcome>>());
      expect(
        (res as Failed<RestyleOutcome>).issues.first.code,
        equals(IssueCode.encryptedPdf),
      );
    });

    test('يرفض ملف PDF الموقَّع رقميًا بـsignedPdf', () {
      final signed = _buildClassicPdf(
        contentStream: '0 0 0 rg',
        extraObject:
            '<< /Type /Sig /Filter /Adobe.PPKLite /ByteRange [0 100 200 300] >>',
      );
      final res = restyle(signed, const StylePlan());
      expect(res, isA<Failed<RestyleOutcome>>());
      expect(
        (res as Failed<RestyleOutcome>).issues.first.code,
        equals(IssueCode.signedPdf),
      );
    });

    test('يرفض ملف PDF المبتور بـmalformedPdf', () {
      final broken = Uint8List.fromList(latin1.encode('%PDF-1.7\ngarbage'));
      final res = inspectBytes(broken);
      expect(res, isA<Failed<InspectionReport>>());
      expect(
        (res as Failed<InspectionReport>).issues.first.code,
        equals(IssueCode.malformedPdf),
      );
    });
  });
}
