import 'dart:io';
import 'dart:ui';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/barometer_config_provider.dart';
import 'package:pslab/providers/barometer_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/soundmeter_state_provider.dart';
import 'package:pslab/providers/thermometer_state_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void main() {
  late List<List<dynamic>> soundData;
  late List<List<dynamic>> barometerData;
  late List<List<dynamic>> thermometerData;

  setUpAll(() async {
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    soundData = await exportAndRead('sound meter', [
      ['Timestamp', 'DateTime', 'Readings', 'Latitude', 'Longitude', 'Events'],
      [1796704200000, '2026-12-08 10:00:00.000', 41.5, 0, 0, 'Silence'],
      [1796704200250, '2026-12-08 10:00:00.250', 55.0, 0, 0, 'Silence'],
    ]);
    barometerData = await exportAndRead('barometer', [
      [
        'Timestamp',
        'DateTime',
        'Pressure',
        'Altitude',
        'Latitude',
        'Longitude'
      ],
      [1796704200000, '2026-12-08 10:00:00.000', 0.99, 84.6, 0, 0],
      [1796704200250, '2026-12-08 10:00:00.250', 1.01, -83.2, 0, 0],
    ]);
    thermometerData = await exportAndRead('thermometer', [
      ['Timestamp', 'DateTime', 'Readings', 'Latitude', 'Longitude'],
      [1796704200000, '2026-12-08 10:00:00.000', 24.5, 0, 0],
      [1796704200250, '2026-12-08 10:00:00.250', 25.0, 0, 0],
    ]);
  });

  testWidgets('Sound Meter playback starts at the first reading', (
    tester,
  ) async {
    final provider = SoundMeterStateProvider();
    addTearDown(provider.dispose);

    provider.startPlayback(soundData);

    expect(provider.getDbChartData().map((point) => (point.x, point.y)), [
      (0.0, 41.5),
    ]);

    await tester.pump(const Duration(milliseconds: 250));
    expect(provider.getDbChartData().map((point) => (point.x, point.y)), [
      (0.0, 41.5),
      (0.25, 55.0),
    ]);
    expect(provider.getMinDb(), 41.5);

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
  });

  testWidgets('Barometer playback starts at the first reading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final provider = BarometerStateProvider(BarometerConfigProvider());
    addTearDown(provider.dispose);

    provider.startPlayback(barometerData);

    expect(
      provider.getPressureChartData().map((point) => (point.x, point.y)),
      [(0.0, 0.99)],
    );

    await tester.pump(const Duration(milliseconds: 250));
    expect(
      provider.getPressureChartData().map((point) => (point.x, point.y)),
      [(0.0, 0.99), (0.25, 1.01)],
    );
    expect(provider.getMinPressure(), 0.99);

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
  });

  testWidgets('Thermometer playback starts at the first reading', (
    tester,
  ) async {
    // Starting playback stops the built-in sensor through this channel.
    const channel = MethodChannel('io.pslab/temperature');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final provider = ThermometerStateProvider();

    provider.startPlayback(thermometerData);

    expect(
      provider.getTemperatureChartData().map((point) => (point.x, point.y)),
      [(0.0, 24.5)],
    );

    await tester.pump(const Duration(milliseconds: 250));
    expect(
      provider.getTemperatureChartData().map((point) => (point.x, point.y)),
      [(0.0, 24.5), (0.25, 25.0)],
    );
    expect(provider.getMinTemperature(), 24.5);

    provider.dispose();
  });
}
