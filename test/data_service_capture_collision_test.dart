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

void main() {
  test(
    'importing a same-named Logic Analyzer capture preserves the saved log',
    () async {
      final localizations = await AppLocalizations.delegate.load(
        const Locale('en'),
      );
      registerAppLocalizations(localizations);
      addTearDown(() async => getIt.reset());

      final root = await Directory.systemTemp.createTemp(
        'pslab_capture_import_',
      );
      addTearDown(() async => root.delete(recursive: true));
      final library = await Directory('${root.path}/library').create();
      final incoming = await Directory('${root.path}/incoming').create();
      final service = _LocalDataService(library);
      final name = localizations.logicAnalyzer;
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
        preserveExisting: true,
      );
      expect(firstImport?.uri.pathSegments.last, 'new-capture.csv');

      final occupied = File('${library.path}/capture (2).csv');
      await occupied.writeAsString(originalContents);
      final saved = await service.saveDataFile(
        name,
        'capture',
        data,
        'csv',
        preserveExisting: true,
      );

      expect(saved?.uri.pathSegments.last, 'capture (3).csv');
      expect(await original.readAsString(), originalContents);
      expect(await occupied.readAsString(), originalContents);
      expect(await service.readDataFromFile(saved!), data);
    },
  );
}
