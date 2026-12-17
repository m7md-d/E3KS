/// تصدير مجموعة العمل على سطح المكتب: قراءة وكتابة ذرّية في `Isolate`.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:e3ks_engine/e3ks_engine.dart';

import 'output_writer.dart';
import 'set_exporter.dart';

/// يطبّق خطّة كل ملفّ ويكتب المخرَجات تحت [outDirectory].
///
/// **ولا تُحجَز مساحة ملفٍّ قبل دوره**: البايتات تُقرأ داخل عزلته وتُطلَق
/// بانتهائها، فلا تُفتح أربعون لتنتظر دورها محمَّلة.
Future<SetExport> exportSet({
  required List<ExportJob> jobs,
  required String outDirectory,
  ExportProgress? onProgress,
  Map<String, Uint8List>? memoryBytes,
}) async {
  final entries = <BatchEntry>[];
  final mishaps = <ExportMishap>[];
  var done = 0;
  onProgress?.call(0, jobs.length);

  for (final job in jobs) {
    final outcome = await _exportOne(job, outDirectory);
    if (outcome.entry case final entry?) entries.add(entry);
    if (outcome.mishap case final mishap?) mishaps.add(mishap);
    onProgress?.call(++done, jobs.length);
  }

  return (report: BatchReport(entries), mishaps: mishaps);
}

/// **ملفٌّ سقط لا يُوقف البقيّة** (`BatchEntry.of`): أربعون فيها واحد تالف
/// تعني تسعة وثلاثين مخرَجًا وتقريرًا بالأخير، لا صفرًا وشكوى.
Future<({BatchEntry? entry, ExportMishap? mishap})> _exportOne(
  ExportJob job,
  String outDirectory,
) => Isolate.run(() async {
  final Uint8List bytes;
  try {
    bytes = Uint8List.fromList(File(job.source).readAsBytesSync());
  } on FileSystemException catch (error) {
    return (
      entry: null,
      mishap: (name: job.name, reason: error.osError?.message ?? error.message),
    );
  }

  final result = restyle(bytes, job.plan);
  if (result case Failed(:final issues)) {
    return (entry: BatchEntry(name: job.name, issues: issues), mishap: null);
  }

  // `!` مضمون: ما ليس `Failed` هو `Ok`، وقد رجعنا بالأولى قبل سطر.
  final outcome = (result as Ok<RestyleOutcome>).value;
  final nativeRelative = job.relative.replaceAll('/', Platform.pathSeparator);
  final target = '$outDirectory${Platform.pathSeparator}$nativeRelative';
  try {
    File(target).parent.createSync(recursive: true);
    // **الكتابة ذرّية ومؤقّتها بعيدٌ عن الهدف** (`03`): الصندوق الرملي يمنح
    // إذنًا لما اختاره المستخدم، وملفٌّ مجاور خارجه.
    await writeOutput(target, outcome.bytes);
  } on FileSystemException catch (error) {
    return (
      entry: null,
      mishap: (name: job.name, reason: error.osError?.message ?? error.message),
    );
  }

  return (
    entry: BatchEntry(name: job.name, report: outcome.report),
    mishap: null,
  );
});
