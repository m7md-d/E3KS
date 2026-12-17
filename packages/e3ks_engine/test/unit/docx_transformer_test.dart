/// اختبارات التحويل، وبقيّة اختبارات الانحدار الإلزامية — `04` §3.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:test/test.dart';

import '../fixtures/docx_fixture.dart';

HexColor hex(String v) => HexColor.tryParse(v)!;

RestyleOutcome restyleOrFail(Uint8List source, StylePlan plan) {
  final result = restyle(source, plan);
  if (result case Failed(:final issues)) fail('تحويل: ${issues.join("، ")}');
  return (result as Ok<RestyleOutcome>).value;
}

DocumentPackage openOrFail(Uint8List bytes) {
  final opened = DocumentPackage.open(bytes);
  if (opened case Failed(:final issues)) fail('فتح: ${issues.join("، ")}');
  return (opened as Ok<DocumentPackage>).value;
}

/// البوابة كما يستدعيها المسار: فحوص الحاوية المشتركة ثم فحوص الصيغة.
List<EngineIssue> gateOf(DocumentPackage package) => [
  ...checkPackage(package, gateFor: formatOrFail(package).gateFor),
];

/// يمرّ عبر الواجهة العامة لا عبر أصناف الصيغة مباشرةً: هكذا يستدعيها
/// التطبيق، وهكذا يُختبَر التعرّف على الصيغة مع كل اختبار.
DocumentFormat formatOrFail(DocumentPackage package) {
  final detected = formatFor(package);
  if (detected case Failed(:final issues)) fail('الصيغة: ${issues.join("، ")}');
  return (detected as Ok<DocumentFormat>).value;
}

void main() {
  group('الأمانة أثناء التحويل', () {
    test('خطة فارغة لا تغيّر أي جزء', () {
      // أقوى برهان على أن التحويل لا يعبث بما لم يُطلَب — `04` §1.
      final source = buildFixtureDocx();
      final outcome = restyleOrFail(source, const StylePlan());

      expect(outcome.report.changedNothing, isTrue);
      final before = openOrFail(source);
      final after = openOrFail(outcome.bytes);
      for (final name in before.partNames) {
        expect(
          after.bytesOf(name),
          equals(before.bytesOf(name)),
          reason: 'الجزء $name تغيّر بخطة فارغة',
        );
      }
    });

    test('تبديل لون واحد يمسّ الأجزاء التي فيها ذلك اللون فقط', () {
      final source = buildFixtureDocx();
      final outcome = restyleOrFail(
        source,
        StylePlan(colors: {hex('4F81BD'): hex('00635D')}),
      );

      // 4F81BD لا يوجد إلا في styles.xml.
      expect(outcome.report.changedParts, equals(['word/styles.xml']));

      final before = openOrFail(source);
      final after = openOrFail(outcome.bytes);
      for (final name in before.partNames) {
        if (name == 'word/styles.xml') continue;
        expect(
          after.bytesOf(name),
          equals(before.bytesOf(name)),
          reason: 'الجزء $name تغيّر بلا سبب',
        );
      }
    });

    test('مستندٌ جزء أنواع المحتوى فيه آخِرًا يُصدَّر', () {
      // **وقع عند مستخدم:** مولّدٌ غير Word كتب `[Content_Types].xml` آخر
      // مُدخَل، فرفضته البوابة عند الكتابة — «ترتيب أجزاء الملف غير سليم» —
      // ولا سبيل عنده إلى إصلاح ترتيب أرشيف. الحاوية تقدّمه الآن، فيخرج
      // المستند سليمًا بالترتيب الذي يفرضه `02` §1.
      final source = buildContentTypesLastDocx();
      final outcome = restyleOrFail(
        source,
        StylePlan(colors: {hex('4C2FB8'): hex('00635D')}),
      );

      final after = openOrFail(outcome.bytes);
      expect(after.partNames.first, equals('[Content_Types].xml'));
      expect(gateOf(after), isEmpty);

      // والأجزاء نفسها لم تتحرّك: ما لم يُطلَب تبديله يخرج ببايتاته.
      final before = openOrFail(source);
      for (final name in before.partNames) {
        if (outcome.report.changedParts.contains(name)) continue;
        expect(
          after.bytesOf(name),
          equals(before.bytesOf(name)),
          reason: 'الجزء $name تغيّر بلا سبب',
        );
      }
    });
  });

  group('انحدار إلزامي', () {
    test('#2 — حقل PAGE يخرج سليمًا بناءً وناتجًا', () {
      // تجميد رقم الصفحة خلل لا يظهر عند الفتح، بل بعد الطباعة — `02` §4.
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        const StylePlan(fonts: FontPlan(latin: 'IBM Plex Sans')),
      );
      final footer = openOrFail(outcome.bytes).textOf('word/footer1.xml')!;

      expect('begin'.allMatches(footer).length, equals(1));
      expect('end"'.allMatches(footer).length, equals(1));
      expect(
        footer,
        contains('<w:instrText xml:space="preserve"> PAGE </w:instrText>'),
      );
      expect(
        footer,
        contains('<w:t>1</w:t>'),
        reason: 'ناتج الحقل المخزَّن يجب ألّا يُمَس',
      );
    });

    test('#4 — docProps لا تُمَس في مسار الستايل', () {
      // فصل الاهتمامات — `00` §2.
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        StylePlan(colors: {hex('4C2FB8'): hex('00635D')}),
      );
      expect(
        outcome.report.changedParts.any((p) => p.startsWith('docProps')),
        isFalse,
      );
    });

    test('#5 — الخط أحادي العرض محميّ ولا يُبدَّل', () {
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        const StylePlan(
          fonts: FontPlan(
            latin: 'IBM Plex Sans',
            arabic: 'IBM Plex Sans Arabic',
          ),
          preserveFonts: {'DejaVu Sans Mono'},
        ),
      );
      final body = openOrFail(outcome.bytes).textOf('word/document.xml')!;

      expect(body, contains('DejaVu Sans Mono'), reason: 'كتلة الكود انكسرت');
      expect(
        outcome.report.preservedFonts['DejaVu Sans Mono'],
        greaterThan(0),
        reason: 'الحماية يجب أن تُذكر في التقرير لا أن تجري بصمت',
      );
    });

    test('#6 — سمة الثيم تُحذف عند تبديل اللون الصريح', () {
      // بقاؤها قد يُعيد اللون القديم في بعض المستوردات — `02` §6.
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        StylePlan(colors: {hex('4C2FB8'): hex('00635D')}),
      );
      final body = openOrFail(outcome.bytes).textOf('word/document.xml')!;

      expect(body, contains('w:val="00635D"'));
      expect(body, isNot(contains('w:themeColor')));
      expect(outcome.report.themeAttributesRemoved, greaterThan(0));
    });

    test('#8 — العربي يُبدَّل عبر cs لا ascii وحدها', () {
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        const StylePlan(
          fonts: FontPlan(
            latin: 'IBM Plex Sans',
            arabic: 'IBM Plex Sans Arabic',
          ),
        ),
      );
      final body = openOrFail(outcome.bytes).textOf('word/document.xml')!;

      expect(body, contains('w:cs="IBM Plex Sans Arabic"'));
      expect(body, contains('w:ascii="IBM Plex Sans"'));
      expect(body, isNot(contains('Traditional Arabic')));
      expect(
        outcome.report.fontReplacements['Traditional Arabic'],
        greaterThan(0),
      );
    });

    test('#3 — الترويسة تُحوَّل مثل المتن', () {
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        StylePlan(colors: {hex('4C2FB8'): hex('00635D')}),
      );
      expect(outcome.report.changedParts, contains('word/header1.xml'));
      expect(
        openOrFail(outcome.bytes).textOf('word/header1.xml'),
        contains('00635D'),
      );
    });

    test('خطوط DrawingML في theme1.xml تُبدَّل في Word وتُحترم الحماية', () {
      // `02` §7: تجاهل `theme1.xml` يجعل الخطّ القديم يعود على النصّ الموروث.
      const themeXml = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Office">
<a:themeElements><a:fontScheme name="Office">
<a:majorFont><a:latin typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface="Traditional Arabic"/></a:majorFont>
<a:minorFont><a:latin typeface="DejaVu Sans Mono"/><a:ea typeface=""/><a:cs typeface="Arial"/></a:minorFont>
</a:fontScheme></a:themeElements></a:theme>''';

      const docWithThemeAttr = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body><w:p>
<w:r><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:asciiTheme="minorHAnsi" w:cstheme="minorBidi"/></w:rPr><w:t>Hello مرحبا</w:t></w:r>
</w:p></w:body></w:document>''';

      final archive = Archive();
      final parts = {
        ...fixtureParts,
        'word/document.xml': docWithThemeAttr,
        'word/theme/theme1.xml': themeXml,
      };
      for (final entry in parts.entries) {
        archive.add(
          ArchiveFile.bytes(entry.key, utf8.encode(entry.value.trim())),
        );
      }
      final source = ZipEncoder().encodeBytes(archive);

      final outcome = restyleOrFail(
        source,
        const StylePlan(
          fonts: FontPlan(
            latin: 'IBM Plex Sans',
            arabic: 'IBM Plex Sans Arabic',
          ),
          preserveFonts: {'DejaVu Sans Mono'},
        ),
      );
      final after = openOrFail(outcome.bytes);
      final rebuiltTheme = after.textOf('word/theme/theme1.xml')!;
      expect(rebuiltTheme, contains('typeface="IBM Plex Sans"'));
      expect(rebuiltTheme, contains('typeface="IBM Plex Sans Arabic"'));
      expect(rebuiltTheme, contains('typeface="DejaVu Sans Mono"'));
      expect(rebuiltTheme, isNot(contains('Calibri Light')));
      expect(rebuiltTheme, isNot(contains('Traditional Arabic')));

      // تبديل اللاتيني وحده يحذف `w:asciiTheme` ويُبقي `w:cstheme` بلا مساس.
      final latinOnly = restyleOrFail(
        source,
        const StylePlan(fonts: FontPlan(latin: 'IBM Plex Sans')),
      );
      final rebuiltDoc = openOrFail(
        latinOnly.bytes,
      ).textOf('word/document.xml')!;
      expect(rebuiltDoc, contains('w:ascii="IBM Plex Sans"'));
      expect(rebuiltDoc, isNot(contains('w:asciiTheme')));
      expect(rebuiltDoc, contains('w:cstheme="minorBidi"'));
    });
  });

  group('التقرير لا يصمت', () {
    test('لون في الخطة بلا مقابل في المستند يُبلَّغ', () {
      final result = restyle(
        buildFixtureDocx(),
        StylePlan(colors: {hex('ABCDEF'): hex('123456')}),
      );
      expect(result.isOk, isTrue, reason: 'تنبيه لا يمنع النجاح');
      expect(result.issues.single.code, equals(IssueCode.unmatchedMapping));
      expect(
        (result as Ok<RestyleOutcome>).value.report.unmatchedColors,
        contains(hex('ABCDEF')),
      );
    });

    test('"auto" لا تُبدَّل ولو رُسمت في الخريطة', () {
      final outcome = restyleOrFail(
        buildFixtureDocx(),
        StylePlan(colors: {hex('000000'): hex('00635D')}),
      );
      expect(
        openOrFail(outcome.bytes).textOf('word/document.xml'),
        contains('<w:color w:val="auto"/>'),
      );
    });
  });

  group('البوابة ترفض المخرج المكسور', () {
    test('تكشف <w:t> بلا نص وتمنع الكتابة', () {
      // محاكاة الخلل الذي أوقع مستورد Google Docs — `02` §3.
      final package = openOrFail(buildFixtureDocx());
      final broken = package
          .textOf('word/header1.xml')!
          .replaceAll(
            '<w:t>Header line</w:t>',
            '<w:t xml:space="preserve"></w:t>',
          );
      package.putText('word/header1.xml', broken);

      final issues = gateOf(package);
      expect(issues, hasLength(1));
      expect(issues.single.code, equals(IssueCode.emptyTextNode));
      expect(issues.single.part, equals('word/header1.xml'));
    });

    test('تكشف <w:t/> المغلق على نفسه', () {
      // **مسارٌ منفصل في البوابة التدفّقية**: العنصر المغلق على نفسه لا
      // يُنتج حدث نهاية، فيُحكَم عليه عند بدايته. وهو فارغ كنظيره تمامًا.
      final package = openOrFail(buildFixtureDocx());
      final broken = package
          .textOf('word/header1.xml')!
          .replaceAll('<w:t>Header line</w:t>', '<w:t/>');
      package.putText('word/header1.xml', broken);

      final issues = gateOf(package);
      expect(issues, hasLength(1));
      expect(issues.single.code, equals(IssueCode.emptyTextNode));
    });

    test('المسافة وحدها نصٌّ، فلا تُرفض', () {
      // **الإيجابية الكاذبة أسوأ من الفوات**: رفض الكتابة على مستند سليم
      // يمنع المستخدم من عمله بلا ذنب. والمسافة المحفوظة نصٌّ (`02` §2).
      final package = openOrFail(buildFixtureDocx());
      final spaced = package
          .textOf('word/header1.xml')!
          .replaceAll(
            '<w:t>Header line</w:t>',
            '<w:t xml:space="preserve"> </w:t>',
          );
      package.putText('word/header1.xml', spaced);

      expect(gateOf(package), isEmpty);
    });

    test('تكشف حقلًا غير متوازن', () {
      final package = openOrFail(buildFixtureDocx());
      final broken = package
          .textOf('word/footer1.xml')!
          .replaceAll('<w:r><w:fldChar w:fldCharType="end"/></w:r>', '');
      package.putText('word/footer1.xml', broken);

      final issues = gateOf(package);
      expect(issues.single.code, equals(IssueCode.unbalancedField));
    });

    test('مخرج سليم يمرّ بلا اعتراض', () {
      final package = openOrFail(buildFixtureDocx());
      expect(gateOf(package), isEmpty);
    });
  });

  group('مستند حقيقي', () {
    const realPath =
        '../../../_lab/الحرس/SCyWF_Assessment_Operations_Manual_Stage0_PreExam_MainExam.docx';

    test('إعادة تنسيق كاملة تمرّ من البوابة وتُبقي ما لم يُطلَب', () {
      final file = File(realPath);
      if (!file.existsSync()) {
        markTestSkipped('لا يوجد مستند حقيقي في $realPath');
        return;
      }
      final source = Uint8List.fromList(file.readAsBytesSync());
      final outcome = restyleOrFail(
        source,
        StylePlan(
          colors: {
            hex('4C2FB8'): hex('00635D'),
            hex('33206F'): hex('00403C'),
            hex('667085'): hex('5B6B69'),
          },
          fonts: const FontPlan(
            latin: 'IBM Plex Sans',
            arabic: 'IBM Plex Sans Arabic',
          ),
          preserveFonts: const {'DejaVu Sans Mono', 'Courier', 'Symbol'},
        ),
      );

      expect(outcome.report.totalColorReplacements, greaterThan(150));
      expect(outcome.report.unmatchedColors, isEmpty);
      expect(
        outcome.report.preservedFonts.keys,
        containsAll(<String>['DejaVu Sans Mono']),
      );

      // المخرج يُفتح ويحوي نفس عدد الأجزاء، والبوابة راضية عنه.
      final after = openOrFail(outcome.bytes);
      expect(after.partNames, equals(openOrFail(source).partNames));
      expect(gateOf(after), isEmpty);

      // ما لم يكن في الخطة لم يُمَس.
      final report = formatOrFail(after).inspect(after);
      final colors = (report as Ok<InspectionReport>).value.colors.map(
        (c) => c.color.value,
      );
      expect(colors, contains('#00635D'));
      expect(colors, isNot(contains('#4C2FB8')));
      expect(colors, contains('#FDECEC'), reason: 'لون لم يُطلب تبديله');
    });
  });
}
