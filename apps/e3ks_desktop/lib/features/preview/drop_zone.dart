/// منطقة الإسقاط — تسكن داخل مساحة المعاينة.
///
/// لا شاشة فتح منفصلة: الواجهة الكاملة ظاهرة من اللحظة الأولى، فيرى المستخدم
/// إلى أين هو ذاهب قبل أن يبدأ. ومكان الملف بعد فتحه هو نفسه مكان إسقاطه.
library;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/l10n_extensions.dart';
import '../../app/theme.dart';
import '../../data/platform_files.dart';
import '../../shared/widgets/mirror_mark.dart';

class DropZone extends StatelessWidget {
  const DropZone({
    super.key,
    required this.onBrowse,
    required this.busy,
    required this.dragging,
    this.errors = const [],
  });

  /// **الزرّ يستدعي مستعرض الشاشة لا مستعرضًا خاصًّا به.** كان يفتح حوار
  /// ملفٍّ واحد بنفسه، فاختلف عمّا يفعله الزرّ التوأم في الشريط.
  final VoidCallback onBrowse;
  final bool busy;
  final bool dragging;

  /// أسباب الفشل مصاغةً بلغة المستخدم الحالية.
  final List<String> errors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = context.l10n;
    return ColoredBox(
      color: Shade.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 500;
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(narrow ? 20 : 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    MirrorMark(name: t.appName),
                    const SizedBox(height: 8),
                    Text(
                      t.tagline,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                    SizedBox(height: narrow ? 24 : 36),
                    AnimatedContainer(
                      duration: Motion.normal,
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: narrow ? 32 : 48,
                      ),
                      decoration: BoxDecoration(
                        color: dragging ? Shade.mirrorDeep : Shade.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: dragging ? Shade.mirror : Shade.borderStrong,
                          width: dragging ? 2 : 1,
                        ),
                      ),
                      child: busy
                          ? Column(
                              children: [
                                const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  t.reading,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                Icon(
                                  dragging
                                      ? LucideIcons.download
                                      : LucideIcons.fileText,
                                  size: 38,
                                  color: dragging
                                      ? Shade.mirror
                                      : Shade.textFaint,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  t.dropHere,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium,
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  t.orDivider,
                                  style: theme.textTheme.labelSmall,
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: onBrowse,
                                  child: Text(t.chooseFile),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      t.supported,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall,
                    ),
                    if (errors.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _ErrorNote(lines: errors),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// اسم التطبيق وتحته انعكاسه — المرآة في التفصيلة لا في الشعار.
class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.lines});
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Shade.danger.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(Metrics.radiusSmall),
      border: Border.all(color: Shade.danger.withValues(alpha: 0.4)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.circleAlert, size: 17, color: Shade.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                lines.first,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
        for (final line in lines.skip(1)) ...[
          const SizedBox(height: 6),
          Text(line, style: Theme.of(context).textTheme.labelSmall),
        ],
      ],
    ),
  );
}

/// يقرأ الملف من القرص. يبقى في طبقة الواجهة لأنها من تملك الوصول للملفات.
Future<List<int>> readFile(String path) => readPathBytes(path);
