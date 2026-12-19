/// لوحة الخطوط.
///
/// الفصل بين العربي والإنجليزي ظاهر في الواجهة لا مخفيًا في الكود: دمجهما
/// في حقل واحد يكسر أحدهما، والمستخدم لن يعرف لماذا.
library;

import 'package:e3ks_engine/e3ks_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/l10n_extensions.dart';
import '../../app/theme.dart';
import '../../data/font_substitutes.dart';
import '../../data/font_suggestions.dart';
import '../../data/workspace_store.dart';
import '../../shared/widgets/panel.dart';
import 'scope_box.dart';

class FontsPanel extends StatelessWidget {
  const FontsPanel({super.key, required this.store});

  final WorkspaceStore store;

  @override
  Widget build(BuildContext context) {
    final report = store.report;
    final t = context.l10n;
    if (store.document?.format == FormatId.pdf) {
      return Padding(
        padding: const EdgeInsets.all(Metrics.gutter),
        child: EmptyNote(text: t.pdfFontsUnsupported, icon: LucideIcons.type),
      );
    }

    // **الفحص خارج مسار أوّل رسمة**، فالصفحة تُعرَض قبل أن يصل. ولوحةٌ بيضاء
    // في تلك اللحظة تقول «لا شيء هنا» وهي كاذبة (`00` §5).
    if (report == null) {
      return Padding(
        padding: const EdgeInsets.all(Metrics.gutter),
        child: EmptyNote(text: t.inspectingDocument, icon: LucideIcons.type),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(Metrics.gutter),
      children: [
        SectionHeader(title: t.tabFonts, hint: t.fontsHint),
        _FontField(
          label: t.arabicFont,
          value: store.arabicFont,
          suggestions: arabicFontSuggestions,
          onChanged: (v) =>
              store.setArabicFont(v, store.scopeForFont(latin: false)),
          scope: !store.canScope || store.arabicFont == null
              ? null
              : ScopeBox(
                  specific: store.isFontSpecific(latin: false),
                  onChanged: (value) => store.setFontScope(
                    latin: false,
                    to: value ? EditScope.file : EditScope.general,
                  ),
                ),
        ),
        const SizedBox(height: 12),
        _FontField(
          label: t.latinFont,
          value: store.latinFont,
          suggestions: latinFontSuggestions,
          onChanged: (v) =>
              store.setLatinFont(v, store.scopeForFont(latin: true)),
          scope: !store.canScope || store.latinFont == null
              ? null
              : ScopeBox(
                  specific: store.isFontSpecific(latin: true),
                  onChanged: (value) => store.setFontScope(
                    latin: true,
                    to: value ? EditScope.file : EditScope.general,
                  ),
                ),
        ),
        const SizedBox(height: 26),
        SectionHeader(
          title: t.protectedFonts,
          hint: t.protectedFontsHint,
          count: store.preserveFonts.length,
        ),
        for (final font in report.fonts)
          _ProtectedRow(
            font: font,
            protected: store.preserveFonts.contains(font.name),
            onChanged: (v) => store.togglePreserved(
              font.name,
              v,
              store.scopeForPreserved(font.name),
            ),
            scope: !store.canScope || !store.preserveFonts.contains(font.name)
                ? null
                : ScopeBox(
                    specific:
                        store.scopeForPreserved(font.name) == EditScope.file,
                    onChanged: (value) => store.setPreservedScope(
                      font.name,
                      value ? EditScope.file : EditScope.general,
                    ),
                  ),
          ),
        const SizedBox(height: 30),
      ],
    );
  }
}

class _FontField extends StatelessWidget {
  const _FontField({
    required this.label,
    required this.value,
    required this.suggestions,
    required this.onChanged,
    this.scope,
  });

  final String label;
  final String? value;
  final List<String> suggestions;
  final ValueChanged<String?> onChanged;

  /// مربّع الطبقة، أو `null` حيث لا معنى له: لا قاعدة، أو ملفٌّ واحد.
  final Widget? scope;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: theme.textTheme.titleSmall),
              const Spacer(),
              if (value != null)
                TextButton(
                  onPressed: () => onChanged(null),
                  child: Text(context.l10n.keepAsIs),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in suggestions)
                _FontChip(
                  name: name,
                  selected: value == name,
                  onTap: () => onChanged(value == name ? null : name),
                ),
            ],
          ),
          if (scope != null) ...[const SizedBox(height: 8), scope!],
        ],
      ),
    );
  }
}

/// ما يُقال عن عائلةٍ لا تُرسَم بنفسها، أو `null` إن كانت تُرسَم بنفسها.
({String label, String why, IconData icon})? _fitNote(L t, String family) =>
    switch (previewFit(family)) {
      PreviewFit.real => null,
      PreviewFit.substitute => (
        label: t.fitSubstitute,
        why: t.fitSubstituteWhy,
        icon: LucideIcons.replace,
      ),
      PreviewFit.fallback => (
        label: t.fitFallback,
        why: t.fitFallbackWhy,
        icon: LucideIcons.triangleAlert,
      ),
    };

class _FontChip extends StatelessWidget {
  const _FontChip({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final note = _fitNote(context.l10n, name);
    final chip = MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.quick,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Shade.mirrorDeep : Shade.canvas,
            borderRadius: BorderRadius.circular(Metrics.radiusSmall),
            border: Border.all(color: selected ? Shade.mirror : Shade.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // نرسم الاسم بالخطّ نفسه، أو ببديله المطابق مقاسيًّا: ما يراه
                  // المستخدم في الرقاقة هو ما ستُرسم به المعاينة.
                  style: TextStyle(
                    fontFamily: previewFamily(name),
                    fontSize: 13,
                    color: selected ? Shade.mirror : Shade.text,
                    fontWeight: selected ? Type.semiBold : Type.regular,
                  ),
                ),
              ),
              // **العلامة عند الاختيار لا بعده.** من يختار خطًّا لا يُرسَم
              // هنا يرى معاينته لا تتغيّر، فيحسب الأداة عاطلة.
              if (note != null) ...[
                const SizedBox(width: 7),
                Icon(
                  note.icon,
                  size: 12,
                  color: previewFit(name) == PreviewFit.fallback
                      ? Shade.warning
                      : Shade.textFaint,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return note == null ? chip : Tooltip(message: note.why, child: chip);
  }
}

class _ProtectedRow extends StatelessWidget {
  const _ProtectedRow({
    required this.font,
    required this.protected,
    required this.onChanged,
    this.scope,
  });

  final FontUsage font;
  final bool protected;
  final ValueChanged<bool> onChanged;

  /// مربّع الطبقة، أو `null` حيث لا معنى له: لا حماية، أو ملفٌّ واحد.
  final Widget? scope;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.l10n;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Shade.surface,
        borderRadius: BorderRadius.circular(Metrics.radiusSmall),
        border: Border.all(color: Shade.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  font.name,
                  style: TextStyle(
                    fontFamily: previewFamily(font.name),
                    fontSize: 13,
                    color: Shade.text,
                  ),
                ),
                Text(
                  [
                    t.occurrences(font.count),
                    if (font.looksMonospaced) t.likelyCodeFont,
                    // ما يُرسَم به فعلًا، بجوار اسمه: المستخدم يقرأ الصفّ
                    // فيعرف أي نصٍّ في صفحته ليس بخطّه.
                    ?_fitNote(t, font.name)?.label,
                  ].join(' · '),
                  style: theme.textTheme.labelSmall,
                ),
                ?scope,
              ],
            ),
          ),
          Switch(
            value: protected,
            onChanged: onChanged,
            activeThumbColor: Shade.mirror,
          ),
        ],
      ),
    );
  }
}
