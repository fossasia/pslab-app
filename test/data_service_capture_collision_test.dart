import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:csv/csv.dart' as csv;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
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
  _ControlledFile(this.delegate, this.beforeWrite);

  final File delegate;
  final Future<void> Function(File) beforeWrite;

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

  Future<File?> importWithWriteHook(Future<void> Function(File) hook) {
    return IOOverrides.runZoned(
      () => service.saveDataFile(instrument, 'capture', imported, 'csv'),
      createFile: (path) => _ControlledFile(
        Zone.root.run(() => File(path)),
        hook,
      ),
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
