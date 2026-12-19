/// اختبارات واجهة الجوال والشاشات الضيّقة: لا تجاوز تخطيط (overflow)،
/// وكل وظائف سطح المكتب متاحة بيدٍ واحدة، بينما يبقى سطح المكتب كما هو.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:e3ks_desktop/app/theme.dart';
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
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

const _demoDocx = '../../docs/demo/brand-guidelines.docx';

Widget _harness(
  WorkspaceStore store, {
  String locale = 'ar',
  FontService? fonts,
}) {
  final settings = SettingsStore(
    File('${Directory.systemTemp.path}/e3ks_mobile_test_settings.json'),
    Locale(locale),
  );
  final fontService =
      fonts ??
      (FontService(FontCache(Directory.systemTemp))..fetchEnabled = false);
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

void main() {
  testWidgets('واجهة الجوال تعرض شاشة البداية بلا أي overflow في اللغتين', (
    tester,
  ) async {
    for (final locale in ['ar', 'en']) {
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = WorkspaceStore();
      final t = await L.delegate.load(Locale(locale));

      await tester.pumpWidget(_harness(store, locale: locale));
      await tester.pumpAndSettle();

      expect(find.byType(MobileWorkspace), findsOneWidget);
      expect(find.byType(Sidebar), findsNothing);
      expect(find.text(t.tabPreview), findsOneWidget);
      expect(find.text(t.tabColors), findsOneWidget);
      expect(find.text(t.tabFonts), findsOneWidget);
      expect(find.text(t.tabMarks), findsOneWidget);
      expect(find.text(t.tabIdentitiesShort), findsOneWidget);
      expect(find.text(t.dropHere), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('جولة كاملة على مستند حقيقي بعرض جوال 360px بلا overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final bytes = Uint8List.fromList(File(_demoDocx).readAsBytesSync());
    final store = WorkspaceStore();
    await tester.runAsync(
      () => store.open(_demoDocx, 'brand-guidelines.docx', bytes),
    );
    expect(store.hasDocument, isTrue);

    final t = await L.delegate.load(const Locale('ar'));
    await tester.pumpWidget(_harness(store));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // التبديل بين كل تبويبات الشريط السفلي بلا أي overflow.
    for (final label in [
      t.tabColors,
      t.tabFonts,
      t.tabMarks,
      t.tabIdentitiesShort,
      t.tabPreview,
    ]) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'overflow في $label');
    }

    // تعديل لون يعرض شارة التعديلات ويفعّل التصدير.
    final firstColor = store.report!.contentColors.first.color;
    store.mapColor(firstColor, HexColor.tryParse('B03F27')!);
    await tester.pumpAndSettle();
    expect(find.text(t.changesBadge(1)), findsOneWidget);
    expect(tester.takeException(), isNull);

    // تتبّع لون أثناء الوقوف على تبويب الألوان يعيد المستخدم تلقائيًا للمعاينة.
    await tester.tap(find.text(t.tabColors).last);
    await tester.pumpAndSettle();
    store.focusColor(firstColor);
    await tester.pumpAndSettle();
    expect(find.text(t.focusedColor), findsOneWidget);
    expect(tester.takeException(), isNull);

    // ورقة الملفات وحقائق المستند تفتح وتُعرض بسلاسة على 360px.
    await tester.tap(find.byIcon(LucideIcons.files));
    await tester.pumpAndSettle();
    expect(find.text(t.documentFacts), findsOneWidget);
    expect(tester.takeException(), isNull);

    // إغلاق ورقة الملفات وفتح الإعدادات على 360px.
    Navigator.of(tester.element(find.byType(MobileWorkspace))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.settings));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'عرض سطح المكتب (1280px) يُبقي التخطيط الأصلي بلا MobileWorkspace',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final store = WorkspaceStore();
      await tester.pumpWidget(_harness(store));
      await tester.pumpAndSettle();

      expect(find.byType(MobileWorkspace), findsNothing);
      expect(find.byType(Sidebar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
