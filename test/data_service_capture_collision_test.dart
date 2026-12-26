import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:csv/csv.dart' as csv;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/capture_file_lock.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/locator.dart';

class _LocalDataService extends DataService {
  _LocalDataService(this.directory);

  final Directory directory;

  @override
  Future<Directory> getInstrumentDirectory(String instrumentName) async =>
      directory;
}

class _ControlledFile implements File {
  _ControlledFile(this.delegate, this.beforeWrite, {this.beforeOpen});

  final File delegate;
  final Future<void> Function(File) beforeWrite;
  final void Function()? beforeOpen;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) {
    beforeOpen?.call();
    return delegate.open(mode: mode);
  }

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    await beforeWrite(delegate);
    return delegate.writeAsString(contents,
        mode: mode, encoding: encoding, flush: flush);
  }

  @override
  Future<File> rename(String newPath) =>
      Zone.root.run(() => delegate.rename(newPath));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  late Directory library;
  late DataService service;
  const instrument = 'Logic Analyzer';
  final imported = <List<dynamic>>[
    ['label'],
    ['imported'],
  ];
  final recorded = <List<dynamic>>[
    ['label'],
    ['recorded'],
  ];

  setUp(() async {
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    addTearDown(() async => getIt.reset());
    root = await Directory.systemTemp.createTemp('pslab_capture_import_');
    addTearDown(() => root.delete(recursive: true));
    library = await Directory('${root.path}/library').create();
    service = _LocalDataService(library);
  });

  Future<File?> importWithWriteHook(Future<void> Function(File) hook,
      {void Function()? beforeLockOpen}) {
    return IOOverrides.runZoned(
      () => service.saveDataFile(instrument, 'capture', imported, 'csv'),
      createFile: (path) {
        final file = Zone.root.run(() => File(path));
        if (path.endsWith('capture.tmp')) return _ControlledFile(file, hook);
        if (path.endsWith(captureFileLockName) && beforeLockOpen != null) {
          return _ControlledFile(file, hook, beforeOpen: beforeLockOpen);
        }
        return file;
      },
    );
  }

  test('a pending import stays hidden and cannot replace a concurrent save',
      () async {
    final writeStarted = Completer<void>();
    final allowWrite = Completer<void>();
    final pendingImport = importWithWriteHook((_) async {
      writeStarted.complete();
      await allowWrite.future;
    });

    File? regularSave;
    try {
      await writeStarted.future.timeout(const Duration(seconds: 5));
      expect(await service.getSavedFiles(instrument), isEmpty);
      regularSave =
          await service.saveDataFile(instrument, 'capture', recorded, 'csv');
      expect(regularSave?.uri.pathSegments.last, 'capture.csv');
    } finally {
      allowWrite.complete();
      await pendingImport;
    }

    final importedFile = await pendingImport;
    expect(importedFile?.uri.pathSegments.last, 'capture (2).csv');
    expect(await regularSave!.readAsString(), contains('recorded'));
    expect(await importedFile!.readAsString(), contains('imported'));

    final nextSave =
        await service.saveDataFile(instrument, 'capture (2)', recorded, 'csv');
    expect(nextSave?.uri.pathSegments.last, 'capture (2) (2).csv');
    expect(await importedFile.readAsString(), contains('imported'));
  });

  test('saves in separate processes preserve both captures', () async {
    final executable = Platform.isWindows ? 'dart.exe' : 'dart';
    var sdk = File(Platform.resolvedExecutable).parent;
    while (!File.fromUri(sdk.uri.resolve('dart-sdk/bin/$executable'))
            .existsSync() &&
        sdk.parent.path != sdk.path) {
      sdk = sdk.parent;
    }
    final dart = File.fromUri(sdk.uri.resolve('dart-sdk/bin/$executable'));
    final worker = await Process.start(
      dart.existsSync() ? dart.path : executable,
      ['test/fixtures/capture_writer.dart', library.path],
    );
    addTearDown(() async {
      worker.kill();
      await worker.exitCode;
    });
    final output = StreamIterator(
        worker.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    final errors = worker.stderr.transform(utf8.decoder).join();
    addTearDown(output.cancel);
    expect(await output.moveNext().timeout(const Duration(seconds: 10)), isTrue,
        reason: 'Capture worker exited before reserving the name');
    expect(output.current, 'ready');

    final openingLock = Completer<void>();
    final pendingSave =
        importWithWriteHook((_) async {}, beforeLockOpen: openingLock.complete);
    try {
      // Let the second save reach the lock. On the old implementation it
      // completes without acquiring one, and the worker overwrites that save.
      await Future.any([openingLock.future, pendingSave])
          .timeout(const Duration(seconds: 5));
    } finally {
      worker.stdin.writeln('publish');
      await worker.stdin.close();
      await pendingSave;
    }

    expect(await output.moveNext().timeout(const Duration(seconds: 5)), isTrue);
    expect(output.current, 'capture.csv');
    expect(await worker.exitCode, 0, reason: await errors);
    final saved = await pendingSave;
    expect(saved?.uri.pathSegments.last, 'capture (2).csv');
    expect(await saved!.readAsString(), contains('imported'));
    expect(
        await File.fromUri(library.uri.resolve('capture.csv')).readAsString(),
        'worker capture');
  });

  test('deleting the logs leaves the shared lock and staged data intact',
      () async {
    final staging = await library.createTemp('.pslab-save-');
    final pending = await File.fromUri(staging.uri.resolve('capture.tmp'))
        .writeAsString('pending');
    await service.saveDataFile(instrument, 'capture', recorded, 'csv');
    final lock = File.fromUri(library.uri.resolve(captureFileLockName));

    await service.deleteAllFiles(instrument);

    expect(await service.getSavedFiles(instrument), isEmpty);
    expect(await lock.exists(), isTrue);
    expect(await pending.readAsString(), 'pending');
  });

  test('deleting logs removes capture symlinks and preserves their targets',
      () async {
    final target = await File.fromUri(root.uri.resolve('external.csv'))
        .writeAsString('saved');
    final captureLink = Link.fromUri(library.uri.resolve('linked.csv'));
    final danglingLink = Link.fromUri(library.uri.resolve('dangling.csv'));
    try {
      await captureLink.create(target.path);
      await danglingLink.create(root.uri.resolve('missing.csv').toFilePath());
    } on FileSystemException catch (error) {
      if (!Platform.isWindows) rethrow;
      markTestSkipped('Symbolic links are unavailable: ${error.message}');
      return;
    }

    await service.deleteAllFiles(instrument);

    expect(await captureLink.exists(), isFalse);
    expect(await danglingLink.exists(), isFalse);
    expect(await target.readAsString(), 'saved');
  });

  test('a failed write leaves no published or temporary capture', () async {
    final failed = await importWithWriteHook((file) async {
      await file.writeAsString('partial');
      throw const FileSystemException('fixture write failure');
    });

    expect(failed, isNull);
    expect(await library.list().toList(), isEmpty);
    final saved =
        await service.saveDataFile(instrument, 'capture', imported, 'csv');
    expect(saved?.uri.pathSegments.last, 'capture.csv');
  });

  test(
      'a collision at the filename limit shortens the stem without splitting Unicode',
      () async {
    final stem = '${'x' * 242}ééééy';
    final original = File('${library.path}/$stem.csv');
    await original.writeAsString('original');
    final saved = await service.saveDataFile(instrument, stem, imported, 'csv');

    final savedName = saved?.uri.pathSegments.last;
    expect(savedName, '${'x' * 242}éé (2).csv');
    expect(utf8.encode(savedName!), hasLength(254));
    expect(await original.readAsString(), 'original');
    expect(await saved!.readAsString(), contains('imported'));
  });

  test(
    'importing a same-named Logic Analyzer capture preserves the saved log',
    () async {
      final incoming = await Directory('${root.path}/incoming').create();
      final name = getIt.get<AppLocalizations>().logicAnalyzer;
      String capture(String time, int timestamp, double edgeUs) {
        final spots = [
          [const FlSpot(0, 0), FlSpot(edgeUs, 1)],
        ];
        return csv.Csv().encode([
          [name, '2026-12-24', time],
          [
            'Timestamp',
            'DateTime',
            'Readings',
            'maxY',
            'minY',
            'Channels',
            'Edges',
            'Latitude',
            'Longitude',
          ],
          [
            timestamp,
            '2026-12-24 $time.000',
            spots,
            1,
            0,
            ['LA1'],
            ['EVERY EDGE'],
            0,
            0,
          ],
        ]);
      }

      final original = File('${library.path}/capture.csv');
      final source = File('${incoming.path}/capture.csv');
      final originalContents = capture('09:00:00', 1798083000000, 8);
      await original.writeAsString(originalContents);
      await source.writeAsString(capture('09:01:00', 1798083060000, 16));

      final data = await service.readDataFromFile(source);
      expect(data, hasLength(3));
      expect(data.last[2].toString(), contains('16.0'));

      final firstImport = await service.saveDataFile(
        name,
        'new-capture',
        data,
        'csv',
      );
      expect(firstImport?.uri.pathSegments.last, 'new-capture.csv');

      final occupied = File('${library.path}/capture (2).csv');
      await occupied.writeAsString(originalContents);
      final saved = await service.saveDataFile(
        name,
        'capture',
        data,
        'csv',
      );

      expect(saved?.uri.pathSegments.last, 'capture (3).csv');
      expect(await original.readAsString(), originalContents);
      expect(await occupied.readAsString(), originalContents);
      expect(await service.readDataFromFile(saved!), data);
    },
  );
}
