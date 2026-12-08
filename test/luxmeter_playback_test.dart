import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/luxmeter_state_provider.dart';

void main() {
  late List<List<dynamic>> exportedData;
  setUpAll(() async {
    final service = DataService();
    final rows = <List<dynamic>>[
      ['Timestamp', 'DateTime', 'Readings', 'Latitude', 'Longitude'],
      [1796704200000, '2026-12-08 10:00:00.000', 12.5, 0, 0],
      [1796704200250, '2026-12-08 10:00:00.250', 26.5, 0, 0],
    ];
    service.writeMetaData('luxmeter', rows);

    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/recording.csv');
    await file.writeAsString(Csv().encode(rows));
    exportedData = await service.readDataFromFile(file);
  });

  testWidgets('plots real readings from an exported Lux Meter CSV', (
    tester,
  ) async {
    final provider = LuxMeterStateProvider();
    addTearDown(provider.dispose);

    provider.startPlayback(exportedData);

    expect(provider.getLuxChartData().map((point) => (point.x, point.y)), [
      (0.0, 12.5),
    ]);

    await tester.pump(const Duration(milliseconds: 249));
    expect(provider.getDataLength(), 1);

    await tester.pump(const Duration(milliseconds: 1));
    expect(provider.getLuxChartData().map((point) => (point.x, point.y)), [
      (0.0, 12.5),
      (0.25, 26.5),
    ]);
    expect(provider.getMinLux(), 12.5);

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
  });

  testWidgets('starts a legacy single-reading recording immediately', (
    tester,
  ) async {
    final provider = LuxMeterStateProvider();
    addTearDown(provider.dispose);

    provider.startPlayback([
      ['luxmeter', '2026-12-08', '10:00:00'],
      exportedData[1],
      exportedData[2],
    ]);

    expect(provider.getLuxChartData().map((point) => (point.x, point.y)), [
      (0.0, 12.5),
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
  });
}
