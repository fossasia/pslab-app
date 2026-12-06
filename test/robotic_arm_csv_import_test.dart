import 'dart:io';

import 'package:csv/csv.dart' as csv;
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/l10n/app_localizations_en.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/robotic_arm_state_provider.dart';

void main() {
  late Directory temporaryDirectory;
  late String instrument;
  final dataService = DataService();

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'robotic_arm_csv',
    );
    final localizations = AppLocalizationsEn();
    getIt.registerSingleton<AppLocalizations>(localizations);
    instrument = localizations.roboticArmTitle.toLowerCase();
  });

  tearDown(() async {
    await getIt.unregister<AppLocalizations>();
    await temporaryDirectory.delete(recursive: true);
  });

  Future<File> csvFixture(String contents) =>
      File('${temporaryDirectory.path}/timeline.csv').writeAsString(contents);

  test('loads the first step of a one-step Python export', () async {
    final file = await csvFixture(
      'Timestep,Servo1,Servo2,Servo3,Servo4\r\n0,90,null,45,10\r\n',
    );
    final (rows, matchedInstrument) = await dataService.readImportedLog(file, [
      instrument,
    ]);
    final provider = RoboticArmStateProvider();
    addTearDown(provider.dispose);

    expect(matchedInstrument, instrument);
    await provider.importTimelineData(rows);
    expect(provider.timelineDegrees.first, [90.0, null, 45.0, 10.0]);
    expect(rows.first[3], 1000);

    final savedFile = await csvFixture(csv.Csv().encode(rows));
    final (savedRows, savedInstrument) =
        await dataService.readImportedLog(savedFile, [instrument]);
    expect(savedInstrument, instrument);
    await provider.importTimelineData(savedRows);
    expect(provider.timelineDegrees.first, [90.0, null, 45.0, 10.0]);
  });

  test('keeps app-exported metadata and rows intact', () async {
    final file = await csvFixture(
      '$instrument,2026-12-05,09:00:00,60000\n'
      'Timestamp,Servo1,Servo2,Servo3,Servo4,DateTime\n'
      '0,15,30,45,null,2026-12-05 09:00:00.000\n',
    );
    final (rows, matchedInstrument) = await dataService.readImportedLog(file, [
      instrument,
    ]);

    expect(matchedInstrument, instrument);
    expect(rows, await dataService.readDataFromFile(file));
  });

  test('rejects a Python export with a short servo row', () async {
    final file = await csvFixture(
      'Timestep,Servo1,Servo2,Servo3,Servo4\n0,90,null,45\n',
    );
    final (rows, _) = await dataService.readImportedLog(file, [instrument]);

    expect(rows, isEmpty);
  });

  test('rejects malformed and out-of-range servo cells', () async {
    for (final value in ['invalid', '-1', '361', 'NaN', 'Infinity']) {
      final file = await csvFixture(
        'Timestep,Servo1,Servo2,Servo3,Servo4\n0,$value,null,45,10\n',
      );
      final (rows, _) = await dataService.readImportedLog(file, [instrument]);
      expect(rows, isEmpty, reason: value);
    }
  });

  test('keeps steps past one minute and rejects files over capacity', () async {
    String timeline(int steps) => [
          'Timestep,Servo1,Servo2,Servo3,Servo4',
          for (var step = 0; step < steps; step++) '$step,$step,null,45,10',
        ].join('\n');
    final file = await csvFixture(timeline(61));
    final (rows, _) = await dataService.readImportedLog(file, [instrument]);
    final provider = RoboticArmStateProvider();
    addTearDown(provider.dispose);
    await provider.importTimelineData(rows);
    expect(provider.timelineDegrees[60], [60.0, null, 45.0, 10.0]);

    final oversized = await csvFixture(timeline(121));
    final (oversizedRows, _) =
        await dataService.readImportedLog(oversized, [instrument]);
    expect(oversizedRows, isEmpty);
  });

  test('does not import the servo timeline under another instrument', () async {
    final file = await csvFixture(
      'Timestep,Servo1,Servo2,Servo3,Servo4\n0,90,null,45,10\n',
    );
    final (rows, _) = await dataService.readImportedLog(file, [
      dataService.appLocalizations.soundMeter.toLowerCase(),
    ]);

    expect(rows, isEmpty);
  });
}
