/// واجهة الجوال والشاشات الضيّقة: شريط علوي مضغوط، وتبديل سفلي بين المعاينة
/// وأدوات التحكّم، وورقة منبثقة لشجرة الملفات وحقائق المستند.
///
/// **نفس الوظائف كاملة بلا بتر، وبنفس هوية سطح المكتب.** التبديل بين المعاينة
/// واللوحات يعتمد `IndexedStack` ليحفظ موضع التمرير والتكبير عند الرجوع
/// للمعاينة بعد تعديل لون أو خطّ.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n_extensions.dart';
import '../../app/theme.dart';
import '../../data/font_service.dart';
import '../../data/platform_files.dart';
import '../../data/settings_store.dart';
import '../../data/workspace_store.dart';
import '../../shared/widgets/app_menu.dart';
import '../preview/font_notice.dart';
import 'file_tree_panel.dart';
import 'sidebar.dart';

/// العتبة التي تنتقل دونها الشاشة من تخطيط الأعمدة الثلاثة إلى تخطيط الجوال.
///
/// نوافذ سطح المكتب مقفلة بحدٍّ أدنى ١١٨٠ عرضًا، فلا تبلغ هذه العتبة أبدًا
/// ويبقى تخطيط macOS/Windows كما هو بكسلًا ببكسل.
const double mobileWorkspaceBreakpoint = 860;

class MobileWorkspace extends StatefulWidget {
  const MobileWorkspace({
    super.key,
    required this.store,
    required this.settings,
    required this.fonts,
    required this.exporting,
    required this.controls,
    required this.preview,
    required this.onSettings,
    required this.onBrowse,
    required this.onBrowseFolder,
    required this.onExport,
    required this.onExportSet,
  });

  final WorkspaceStore store;
  final SettingsStore settings;
  final FontService fonts;
  final bool exporting;
  final Widget controls;
  final Widget preview;
  final VoidCallback onSettings;
  final VoidCallback onBrowse;
  final VoidCallback onBrowseFolder;
  final VoidCallback onExport;
  final VoidCallback onExportSet;

  @override
  State<MobileWorkspace> createState() => _MobileWorkspaceState();
}

class _MobileWorkspaceState extends State<MobileWorkspace> {
  bool _showPreview = true;
  Object? _lastFocusToken;
  bool _hadDocument = false;

  Object? _focusTokenOf(WorkspaceStore store) =>
      store.focusedColor ?? store.focusedMark;

  @override
  void initState() {
    super.initState();
    _lastFocusToken = _focusTokenOf(widget.store);
    _hadDocument = widget.store.hasDocument;
  }

  @override
  void didUpdateWidget(MobileWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    final store = widget.store;
    final token = _focusTokenOf(store);

    // إذا طلب المستخدم تتبّع لون أو علامة من لوحة الأدوات، ننقله فورًا إلى
    // المعاينة ليرى مواضعها المبرزة على الورقة.
    if (token != null && token != _lastFocusToken && !_showPreview) {
      _showPreview = true;
    }
    _lastFocusToken = token;

    // إغلاق آخر ملفّ يعيد المستخدم إلى شاشة المعاينة/الاختيار.
    if (_hadDocument &&
        !store.hasDocument &&
        store.tab != WorkspaceTab.identities) {
      _showPreview = true;
    }
    _hadDocument = store.hasDocument;
  }

  void _openFilesSheet() {
    final store = widget.store;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Shade.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Metrics.radius),
        ),
        side: BorderSide(color: Shade.border),
      ),
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.78,
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Shade.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: FileTreePanel(
                  store: store,
                  onAddFiles: () {
                    Navigator.of(sheetContext).pop();
                    widget.onBrowse();
                  },
                  onAddFolder: supportsLocalFolders
                      ? () {
                          Navigator.of(sheetContext).pop();
                          widget.onBrowseFolder();
                        }
                      : null,
                ),
              ),
              DocumentFacts(store: store),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;

    return Column(
      children: [
        _MobileTopBar(
          store: store,
          settings: widget.settings,
          exporting: widget.exporting,
          onFiles: _openFilesSheet,
          onSettings: widget.onSettings,
          onBrowse: widget.onBrowse,
          onExport: widget.onExport,
          onExportSet: widget.onExportSet,
        ),
        Expanded(
          child: IndexedStack(
            index: _showPreview ? 0 : 1,
            children: [
              Column(
                children: [
                  if (store.hasDocument)
                    FontNotice(
                      service: widget.fonts,
                      onDetails: widget.onSettings,
                    ),
                  Expanded(child: widget.preview),
                ],
              ),
              widget.controls,
            ],
          ),
        ),
        _MobileNavBar(
          store: store,
          showPreview: _showPreview,
          onPreview: () => setState(() => _showPreview = true),
          onSelectTab: (tab) {
            store.selectTab(tab);
            setState(() => _showPreview = false);
          },
        ),
      ],
    );
  }
}

class _MobileTopBar extends StatelessWidget {
  const _MobileTopBar({
    required this.store,
    required this.settings,
    required this.exporting,
    required this.onFiles,
    required this.onSettings,
    required this.onBrowse,
    required this.onExport,
    required this.onExportSet,
  });

  final WorkspaceStore store;
  final SettingsStore settings;
  final bool exporting;
  final VoidCallback onFiles;
  final VoidCallback onSettings;
  final VoidCallback onBrowse;
  final VoidCallback onExport;
  final VoidCallback onExportSet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.l10n;
    final document = store.document;
    final fileCount = store.files.length;

    return Container(
      decoration: const BoxDecoration(
        color: Shade.surface,
        border: Border(bottom: BorderSide(color: Shade.border)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Theme(
            data: theme.copyWith(visualDensity: VisualDensity.compact),
            child: Row(
              children: [
                if (fileCount > 0) ...[
                  _FilesButton(
                    count: fileCount,
                    tooltip: t.filesPanel,
                    onTap: onFiles,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: document == null
                      ? Text(
                          t.appName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: Type.display,
                            letterSpacing: 3.5,
                            color: Shade.mirror,
                          ),
                        )
                      : InkWell(
                          onTap: onFiles,
                          borderRadius: BorderRadius.circular(
                            Metrics.radiusSmall,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  document.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: Type.semiBold,
                                  ),
                                ),
                                if (store.hasChanges)
                                  Text(
                                    t.changesBadge(store.changeCount),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: Shade.mirror,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                if (store.hasChanges) ...[
                  if (store.hasGeneralEdits)
                    AppMenuButton<EditScope>(
                      tooltip: t.reset,
                      onSelected: store.resetChanges,
                      items: () => [
                        AppMenuChoice(
                          value: EditScope.file,
                          label: t.resetFileEdits,
                        ),
                        AppMenuChoice(
                          value: EditScope.general,
                          label: t.resetGeneralEdits,
                        ),
                      ],
                      child: const _TopIconSurface(icon: LucideIcons.rotateCcw),
                    )
                  else
                    Tooltip(
                      message: t.reset,
                      child: InkWell(
                        onTap: store.resetChanges,
                        borderRadius: BorderRadius.circular(
                          Metrics.radiusSmall,
                        ),
                        child: const _TopIconSurface(
                          icon: LucideIcons.rotateCcw,
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                ],
                if (document == null)
                  FilledButton(
                    onPressed: store.busy ? null : onBrowse,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    child: Text(t.chooseFile, overflow: TextOverflow.visible),
                  )
                else if (store.canScope && store.anyChanges)
                  AppMenuButton<bool>(
                    tooltip: t.export,
                    onSelected: (whole) => whole ? onExportSet() : onExport(),
                    items: () => [
                      AppMenuChoice(value: false, label: t.exportThisFile),
                      AppMenuChoice(value: true, label: t.exportWholeSet),
                    ],
                    child: IgnorePointer(
                      child: _MobileExportButton(
                        exporting: exporting,
                        enabled: !exporting,
                        onPressed: () {},
                      ),
                    ),
                  )
                else
                  _MobileExportButton(
                    exporting: exporting,
                    enabled: store.hasChanges && !exporting,
                    onPressed: onExport,
                  ),
                const SizedBox(width: 4),
                AppMenuButton<Locale>(
                  tooltip: t.language,
                  onSelected: settings.setLocale,
                  items: () => [
                    for (final locale in SettingsStore.supported)
                      AppMenuChoice(
                        value: locale,
                        label: nativeLanguageName(locale),
                        selected: locale == settings.locale,
                      ),
                  ],
                  child: const _TopIconSurface(icon: LucideIcons.languages),
                ),
                const SizedBox(width: 2),
                Tooltip(
                  message: t.settings,
                  child: InkWell(
                    onTap: onSettings,
                    borderRadius: BorderRadius.circular(Metrics.radiusSmall),
                    child: const _TopIconSurface(icon: LucideIcons.settings),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileExportButton extends StatelessWidget {
  const _MobileExportButton({
    required this.exporting,
    required this.enabled,
    required this.onPressed,
  });

  final bool exporting;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    return FilledButton.icon(
      onPressed: enabled ? onPressed : null,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      ),
      icon: exporting
          ? const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(LucideIcons.share, size: 14),
      label: Text(
        exporting ? t.exporting : t.export,
        overflow: TextOverflow.visible,
      ),
    );
  }
}

class _FilesButton extends StatelessWidget {
  const _FilesButton({
    required this.count,
    required this.tooltip,
    required this.onTap,
  });

  final int count;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: Shade.canvas,
      borderRadius: BorderRadius.circular(Metrics.radiusSmall),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Metrics.radiusSmall),
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Metrics.radiusSmall),
            border: Border.all(color: Shade.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.files, size: 15, color: Shade.textMuted),
              if (count > 1) ...[
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: Type.semiBold,
                    color: Shade.mirror,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _TopIconSurface extends StatelessWidget {
  const _TopIconSurface({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 32,
    height: 32,
    child: Center(child: Icon(icon, size: 16, color: Shade.textMuted)),
  );
}

class _MobileNavBar extends StatelessWidget {
  const _MobileNavBar({
    required this.store,
    required this.showPreview,
    required this.onPreview,
    required this.onSelectTab,
  });

  final WorkspaceStore store;
  final bool showPreview;
  final VoidCallback onPreview;
  final ValueChanged<WorkspaceTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final fontChanges =
        (store.latinFont != null ? 1 : 0) + (store.arabicFont != null ? 1 : 0);

    return Container(
      decoration: const BoxDecoration(
        color: Shade.surface,
        border: Border(top: BorderSide(color: Shade.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _MobileNavItem(
                icon: LucideIcons.eye,
                label: t.tabPreview,
                selected: showPreview,
                onTap: onPreview,
              ),
              _MobileNavItem(
                icon: LucideIcons.palette,
                label: t.tabColors,
                selected: !showPreview && store.tab == WorkspaceTab.colors,
                changes: store.colorMap.length,
                onTap: () => onSelectTab(WorkspaceTab.colors),
              ),
              _MobileNavItem(
                icon: LucideIcons.type,
                label: t.tabFonts,
                selected: !showPreview && store.tab == WorkspaceTab.fonts,
                changes: fontChanges,
                onTap: () => onSelectTab(WorkspaceTab.fonts),
              ),
              _MobileNavItem(
                icon: LucideIcons.highlighter,
                label: t.tabMarks,
                selected: !showPreview && store.tab == WorkspaceTab.marks,
                changes: store.liftedMarks.length,
                onTap: () => onSelectTab(WorkspaceTab.marks),
              ),
              _MobileNavItem(
                icon: LucideIcons.bookmark,
                label: t.tabIdentitiesShort,
                selected: !showPreview && store.tab == WorkspaceTab.identities,
                onTap: () => onSelectTab(WorkspaceTab.identities),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileNavItem extends StatelessWidget {
  const _MobileNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.changes = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int changes;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedContainer(
                duration: Motion.quick,
                curve: Motion.standard,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: selected ? Shade.mirrorDeep : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: selected ? Shade.mirror : Shade.textMuted,
                ),
              ),
              if (changes > 0)
                PositionedDirectional(
                  top: -3,
                  end: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Shade.mirror,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$changes',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: Type.bold,
                        color: Shade.onMirror,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? Type.semiBold : Type.regular,
                color: selected ? Shade.mirror : Shade.textMuted,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
