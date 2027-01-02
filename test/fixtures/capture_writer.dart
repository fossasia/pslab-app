import 'dart:convert';
import 'dart:io';

import 'package:pslab/others/capture_file_lock.dart';

Future<void> main(List<String> args) async {
  final library = Directory(args.single);
  final staging = await library.createTemp('.pslab-save-');
  try {
    final capture = await File.fromUri(staging.uri.resolve('capture.tmp'))
        .writeAsString('worker capture');
    await withCaptureFileLock(library, () async {
      final destination = File.fromUri(library.uri.resolve('capture.csv'));
      if (await destination.exists()) {
        throw StateError('First writer expected a free capture name');
      }
      stdout.writeln('ready');
      await stdin.transform(utf8.decoder).transform(const LineSplitter()).first;
      final saved = await capture.rename(destination.path);
      stdout.writeln(saved.uri.pathSegments.last);
    });
  } finally {
    await staging.delete(recursive: true);
  }
}
