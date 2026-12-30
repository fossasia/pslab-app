import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/accelerometer_state_provider.dart';
import 'package:pslab/providers/compass_provider.dart';
import 'package:pslab/providers/gyroscope_state_provider.dart';

Future<List<List<dynamic>>> exportAndRead(
  String instrumentName,
  List<List<dynamic>> rows,
) async {
  final service = DataService();
  service.writeMetaData(instrumentName, rows);

  final directory = await Directory.systemTemp.createTemp();
  addTearDown(() => directory.delete(recursive: true));
  final file = File('${directory.path}/recording.csv');
  await file.writeAsString(Csv().encode(rows));
  return service.readDataFromFile(file);
}

const axisHeader = [
  'Timestamp',
  'DateTime',
  'ReadingsX',
  'ReadingsY',
  'ReadingsZ',
  'Latitude',
  'Longitude'
];

void main() {
  testWidgets('Accelerometer playback starts at the first reading', (
    tester,
  ) async {
    final data = await tester.runAsync(
      () => exportAndRead('accelerometer', [
        axisHeader,
        [1796704200000, '2026-12-08 10:00:00.000', 1.5, 2.5, 9.5, 0, 0],
        [1796704200250, '2026-12-08 10:00:00.250', 1.0, 2.0, 9.0, 0, 0],
      ]),
    );
    final provider = AccelerometerStateProvider();

    await provider.startPlayback(data!);

    expect(provider.getAxisData('x').last.y, 1.5);
    expect(provider.getAxisData('z').last.y, 9.5);

    await tester.pump(const Duration(seconds: 2));
    expect(provider.isPlayingBack, isFalse);
  });

  testWidgets('Gyroscope playback starts at the first reading', (
    tester,
  ) async {
    final data = await tester.runAsync(
      () => exportAndRead('gyroscope', [
        axisHeader,
        [1796704200000, '2026-12-08 10:00:00.000', 0.5, -0.25, 0.75, 0, 0],
        [1796704200250, '2026-12-08 10:00:00.250', 0.1, 0.2, 0.3, 0, 0],
      ]),
    );
    final provider = GyroscopeProvider();

    provider.startPlayback(data!);

    expect(provider.xValue, 0.5);
    expect(provider.zValue, 0.75);

    await tester.pump(const Duration(seconds: 2));
    expect(provider.isPlayingBack, isFalse);
  });

  testWidgets('Compass playback starts at the first reading', (tester) async {
    final data = await tester.runAsync(
      () => exportAndRead('compass', [
        [
          'Timestamp',
          'DateTime',
          'Bx',
          'By',
          'Bz',
          'Degree',
          'Latitude',
          'Longitude'
        ],
        [1796704200000, '2026-12-08 10:00:00.000', 20.0, -5.0, 40.0, 30, 0, 0],
        [1796704200250, '2026-12-08 10:00:00.250', 21.0, -4.0, 41.0, 35, 0, 0],
      ]),
    );
    final provider = CompassProvider();

    await provider.startPlayback(data!);

    expect(provider.magnetometerEvent.x, 20.0);
    expect(provider.magnetometerEvent.z, 40.0);

    await tester.pump(const Duration(seconds: 2));
    expect(provider.isPlayingBack, isFalse);
  });
}
