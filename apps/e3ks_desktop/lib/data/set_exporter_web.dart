/// تصدير مجموعة العمل على الويب: تُحزَم المخرَجات في ملفّ ZIP واحد وتُنزَّل.
library;

import 'dart:typed_data';

import 'package:e3ks_engine/e3ks_engine.dart';

import 'output_writer.dart';
import 'set_exporter.dart';

Future<SetExport> exportSet({
  required List<ExportJob> jobs,
  required String outDirectory,
  ExportProgress? onProgress,
  Map<String, Uint8List>? memoryBytes,
}) async {
  final entries = <BatchEntry>[];
  final mishaps = <ExportMishap>[];
  final packed = <String, Uint8List>{};
  var done = 0;
  onProgress?.call(0, jobs.length);

  for (final job in jobs) {
    await Future<void>.value();
    final bytes = memoryBytes?[job.source];
    if (bytes == null) {
      mishaps.add((name: job.name, reason: 'Source bytes unavailable'));
      onProgress?.call(++done, jobs.length);
      continue;
    }

    final result = restyle(bytes, job.plan);
    if (result case Failed(:final issues)) {
      entries.add(BatchEntry(name: job.name, issues: issues));
    } else {
      final outcome = (result as Ok<RestyleOutcome>).value;
      packed[job.relative] = outcome.bytes;
      entries.add(BatchEntry(name: job.name, report: outcome.report));
    }
    onProgress?.call(++done, jobs.length);
  }

  if (packed.isNotEmpty) {
    final archiveName = outDirectory.isEmpty ? 'E3KS-export.zip' : outDirectory;
    await writeOutput(archiveName, packArchive(packed));
  }

  return (report: BatchReport(entries), mishaps: mishaps);
}
