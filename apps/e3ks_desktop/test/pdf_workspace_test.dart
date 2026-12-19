/// اختبارات تكامل واجهة سطح المكتب مع ملفّات PDF السليمة والمشفّرة والمعطوبة.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:e3ks_desktop/app/theme.dart';
import 'package:e3ks_desktop/data/document_loader.dart';
import 'package:e3ks_desktop/data/font_cache.dart';
import 'package:e3ks_desktop/data/font_service.dart';
import 'package:e3ks_desktop/data/identity_store.dart';
import 'package:e3ks_desktop/data/settings_store.dart';
import 'package:e3ks_desktop/data/workspace_store.dart';
import 'package:e3ks_desktop/features/workspace/mobile_workspace.dart';
import 'package:e3ks_desktop/features/workspace/sidebar.dart';
import 'package:e3ks_desktop/features/workspace/workspace_screen.dart';
import 'package:e3ks_desktop/l10n/app_localizations.dart';
import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness(WorkspaceStore store, {String locale = 'ar'}) {
  final settings = SettingsStore(
    File('${Directory.systemTemp.path}/e3ks_pdf_test_settings.json'),
    Locale(locale),
  );
  final fontService = FontService(FontCache(Directory.systemTemp))
    ..fetchEnabled = false;
  final identities = IdentityStore(Directory.systemTemp);

  return MaterialApp(
    theme: buildTheme(),
    locale: Locale(locale),
    supportedLocales: L.supportedLocales,
    localizationsDelegates: const [
      L.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: ListenableBuilder(
      listenable: Listenable.merge([store, identities, settings, fontService]),
      builder: (context, _) => WorkspaceScreen(
        store: store,
        identities: identities,
        settings: settings,
        fonts: fontService,
      ),
    ),
  );
}

Uint8List _samplePdf({bool encrypted = false}) {
  const stream =
      '0.1216 0.2196 0.3922 rg 40 700 400 60 re f\n'
      'BT /F1 18 Tf 0.7725 0.3529 0.0667 rg (Sample PDF Heading) Tj ET\n';
  final out = BytesBuilder();
  out.add(latin1.encode('%PDF-1.4\n'));
  final offsets = <int, int>{};
  void addObj(int id, String body) {
    offsets[id] = out.length;
    out.add(latin1.encode('$id 0 obj\n$body\nendobj\n'));
  }

  addObj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  addObj(2, '<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  addObj(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>',
  );
  addObj(4, '<< /Length ${stream.length} >>\nstream\n$stream\nendstream');
  if (encrypted) {
    addObj(5, '<< /Filter /Standard /V 2 /R 3 >>');
  }

  final maxId = encrypted ? 5 : 4;
  final xref = out.length;
  out.add(latin1.encode('xref\n0 ${maxId + 1}\n0000000000 65535 f \n'));
  for (var i = 1; i <= maxId; i++) {
    out.add(
      latin1.encode('${offsets[i]!.toString().padLeft(10, '0')} 00000 n \n'),
    );
  }
  final enc = encrypted ? ' /Encrypt 5 0 R' : '';
  out.add(
    latin1.encode(
      'trailer\n<< /Size ${maxId + 1} /Root 1 0 R$enc >>\nstartxref\n$xref\n%%EOF\n',
    ),
  );
  return out.takeBytes();
}

void main() {
  testWidgets(
    'فتح PDF في واجهة سطح المكتب يعرض الألوان وتنبيه الخطوط ويصدّر بسلاسة',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final pdfBytes = _samplePdf();
      final store = WorkspaceStore();
      await tester.runAsync(
        () => store.open('/tmp/sample.pdf', 'sample.pdf', pdfBytes),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );

      final t = await L.delegate.load(const Locale('ar'));
      await tester.pumpWidget(_harness(store));
      await tester.pumpAndSettle();

      expect(find.byType(Sidebar), findsOneWidget);
      expect(find.byType(MobileWorkspace), findsNothing);
      expect(store.document?.format, FormatId.pdf);
      expect(store.document?.report?.colors.length, 2);

      // تبويب الخطوط يعرض تنبيه محدودية خطوط PDF بوضوح
      await tester.tap(find.text(t.tabFonts));
      await tester.pumpAndSettle();
      expect(find.text(t.pdfFontsUnsupported), findsOneWidget);

      // تبديل لون وتصدير عبر buildOutput يتحقّق من سلامة المخرج
      final from = HexColor.tryParse('1F3864')!;
      final to = HexColor.tryParse('B03F27')!;
      store.mapColor(from, to);
      await tester.pumpAndSettle();

      final exported = await tester.runAsync(
        () => buildOutput(pdfBytes, store.plan),
      );
      expect(exported!.failure, isNull);
      expect(exported.bytes, isNotNull);
      final reInspected = inspectBytes(exported.bytes!);
      expect(reInspected, isA<Ok<InspectionReport>>());
      expect(
        (reInspected as Ok<InspectionReport>).value.colors.map(
          (c) => c.color.value,
        ),
        contains('#B03F27'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('فتح PDF مشفّر وملف معطوب يعرض سبب الرفض بلا انهيار', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final t = await L.delegate.load(const Locale('ar'));
    final store = WorkspaceStore();
    await tester.pumpWidget(_harness(store));
    await tester.pumpAndSettle();

    await tester.runAsync(
      () => store.open(
        '/tmp/locked.pdf',
        'locked.pdf',
        _samplePdf(encrypted: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.document, isNull);
    expect(store.failure, isNotNull);
    expect(store.failure!.issues.first.code, IssueCode.encryptedPdf);
    expect(find.textContaining(t.errEncryptedPdf), findsWidgets);

    await tester.runAsync(
      () => store.open('/tmp/empty.docx', 'empty.docx', Uint8List(0)),
    );
    await tester.pumpAndSettle();
    expect(store.document, isNull);
    expect(store.failure, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
