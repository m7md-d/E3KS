/// الإعدادات: خطوط المستندات وما تستهلكه من قرص المستخدم.
///
/// المستخدم يرى **ما جلبناه، وكم يزن، ومن أين جاء كل خطّ**، ويحذف ما شاء.
/// جلبنا ملفات إلى قرصه، فمن حقّه أن يراها ويتحكّم بها.
library;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../shared/widgets/app_dialog.dart';
import '../../app/about.dart';
import '../../app/l10n_extensions.dart';
import '../../app/theme.dart';
import '../../data/font_cache.dart';
import '../../data/font_service.dart';
import '../../data/platform_files.dart';
import '../../data/settings_store.dart';
import '../../shared/widgets/panel.dart';
import 'licenses_screen.dart';

Future<void> showSettings(
  BuildContext context,
  FontService fonts,
  SettingsStore settings,
) => showAppDialog<void>(
  context,
  (_) => Dialog(
    backgroundColor: Shade.surface,
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Metrics.radius),
      side: const BorderSide(color: Shade.border),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 560),
      child: _SettingsBody(fonts: fonts, settings: settings),
    ),
  ),
);

class _SettingsBody extends StatefulWidget {
  const _SettingsBody({required this.fonts, required this.settings});
  final FontService fonts;
  final SettingsStore settings;

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  /// حصيلة آخر إضافة: اسم ما أُضيف، أو سبب التعذّر.
  String? _addNote;

  @override
  void initState() {
    super.initState();
    widget.fonts.addListener(_onFonts);
  }

  @override
  void dispose() {
    widget.fonts.removeListener(_onFonts);
    super.dispose();
  }

  void _onFonts() {
    if (mounted) setState(() {});
  }

  /// يضيف خطًّا من قرص المستخدم.
  ///
  /// **الخطّ ملفٌّ عنده لا خدمةٌ عندنا.** حين لا نجد خطّ المستند على الشبكة،
  /// أو يكون خطًّا خاصًّا لا يُنشر أصلًا، يبقى عند صاحب المستند نفسه — وهذا
  /// أقصر طريق إلى معاينة صادقة.
  /// **المجلد يُختار مرّةً ويبقى.** ملفّاته لا تُنسَخ إلينا: تُقرأ من مكانها
  /// عند الحاجة، فما يزيده المستخدم فيه يبلغ المعاينة بلا خطوة أخرى.
  /// إعادة محاولة ما لم يُحلّ. موضعها هنا: الحصيلة تُقرأ هنا، والزرّ في
  /// المعاينة يَعِد بما لا يملكه.
  Future<void> _retry() => widget.fonts.retryMissing();

  Future<void> _chooseFolder() async {
    final path = await getDirectoryPath();
    if (path == null) return;
    await widget.settings.setFontFolder(path);
    if (mounted) setState(() {});
  }

  Future<void> _addFont() async {
    const type = XTypeGroup(label: 'Fonts', extensions: ['ttf', 'otf']);
    final file = await openFile(acceptedTypeGroups: const [type]);
    if (file == null) return;

    final family = await widget.fonts.addFromFile(await file.readAsBytes());
    if (!mounted) return;
    setState(() {
      _addNote = family == null
          ? context.l10n.fontAddFailed
          : context.l10n.fontAdded(family);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final cached = widget.fonts.cache.list();
    final total = cached.fold(0, (sum, f) => sum + f.bytes);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Metrics.gutter,
            Metrics.gutter,
            Metrics.gutter,
            0,
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.settings, size: 18, color: Shade.mirror),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t.settings,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(LucideIcons.x, size: 16),
                color: Shade.textFaint,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(Metrics.gutter),
            children: [
              SectionHeader(title: t.fontsSection, hint: t.fontsSectionHint),

              // الجلب: قرار المستخدم لا قرارنا.
              Panel(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.fetchFonts,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            t.fetchFontsHint,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: widget.fonts.fetchEnabled,
                      activeThumbColor: Shade.mirror,
                      onChanged: (v) =>
                          setState(() => widget.fonts.setFetchEnabled(v)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // **قرصه قبل الشبكة.** ما لا تخدمه قناة عامّة — Segoe UI و
              // Aptos وخطوط العربية الويندوزية — لا يبلغ المعاينة إلا من
              // هنا، ولا يُنسَخ إلينا: ملفّه يبقى في مكانه.
              if (supportsLocalFolders) ...[
                Panel(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.fontFolder,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.settings.fontFolder ?? t.fontFolderHint,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _chooseFolder,
                        child: Text(
                          t.batchChoose,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                      if (widget.settings.fontFolder != null)
                        IconButton(
                          onPressed: () async {
                            await widget.settings.setFontFolder(null);
                            if (mounted) setState(() {});
                          },
                          icon: const Icon(LucideIcons.x, size: 14),
                          color: Shade.textMuted,
                          visualDensity: VisualDensity.compact,
                          tooltip: t.fontFolderClear,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
              ] else
                const SizedBox(height: 12),

              SectionHeader(
                title: t.cachedFonts,
                count: cached.length,
                hint: '${t.cacheSize}: ${formatBytes(total)}',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: _addFont,
                      icon: const Icon(LucideIcons.plus, size: 14),
                      label: Text(t.addFont),
                    ),
                    if (cached.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => setState(widget.fonts.forgetAll),
                        icon: const Icon(LucideIcons.trash2, size: 14),
                        label: Text(t.deleteAllFonts),
                      ),
                  ],
                ),
              ),
              if (_addNote != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _addNote!,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              if (cached.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: EmptyNote(
                    text: t.noCachedFonts,
                    icon: LucideIcons.type,
                  ),
                )
              else ...[
                for (final font in cached)
                  _CachedRow(
                    font: font,
                    onDelete: () => setState(() => widget.fonts.forget(font)),
                  ),
                const SizedBox(height: 8),
                Text(
                  t.fontDeletedNote,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],

              if (widget.fonts.statuses.isNotEmpty) ...[
                const SizedBox(height: 26),
                SectionHeader(
                  title: t.fontsSection,
                  count: widget.fonts.statuses.length,
                  trailing: widget.fonts.missing.isEmpty
                      ? null
                      : TextButton.icon(
                          onPressed: widget.fonts.retrying ? null : _retry,
                          icon: widget.fonts.retrying
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(LucideIcons.refreshCw, size: 14),
                          label: Text(t.retryFonts),
                        ),
                ),
                for (final status in widget.fonts.statuses)
                  _StatusRow(status: status),
              ],

              const SizedBox(height: 26),
              SectionHeader(title: t.aboutSection),
              const _About(),
            ],
          ),
        ),
      ],
    );
  }
}

class _CachedRow extends StatelessWidget {
  const _CachedRow({required this.font, required this.onDelete});

  final CachedFont font;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(
      color: Shade.canvas,
      borderRadius: BorderRadius.circular(Metrics.radiusSmall),
      border: Border.all(color: Shade.border),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            font.family,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Text(
          formatBytes(font.bytes),
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(width: 6),
        IconButton(
          onPressed: onDelete,
          icon: const Icon(LucideIcons.trash2, size: 15),
          color: Shade.textFaint,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.deleteFont,
        ),
      ],
    ),
  );
}

/// من أين جاء كل خطّ — أو لماذا لم يأتِ.
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.status});
  final FontStatus status;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final ok = status.origin.isResolved;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            ok ? LucideIcons.check : LucideIcons.triangleAlert,
            size: 13,
            color: ok ? Shade.success : Shade.warning,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              status.family,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Text(
            status.origin.label(t),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

/// الحقوق والرخصة.
///
/// GPL‑3 §5 تُلزم البرنامج التفاعلي بعرض إشعاراته، فهذا شرطُ ترخيص لا زينة.
/// ورخصة الخطّ المضمَّن مسجَّلة في `registerBundledLicenses` فتظهر مع البقيّة.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final text = Theme.of(context).textTheme;
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(t.aboutCopyright, style: text.bodyMedium)),
              Text(appVersion, style: text.labelSmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(t.aboutLicense, style: text.labelSmall),
          const SizedBox(height: 4),
          SelectableText(
            sourceUrl,
            style: text.labelSmall?.copyWith(color: Shade.mirror),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () {
                // نُغلق الحوار أولًا: شاشةٌ كاملة تفتح فوق حوارٍ مفتوح تترك
                // الحوار معتمًا خلفها — وهو التداخل بعينه. ونمسك بالملاح
                // قبل الإغلاق لأن سياق الزرّ يبطل بعده.
                final navigator = Navigator.of(context);
                navigator.pop();
                navigator.push(licensesRoute());
              },
              icon: const Icon(LucideIcons.scale, size: 14),
              label: Text(t.componentLicenses),
            ),
          ),
        ],
      ),
    );
  }
}
