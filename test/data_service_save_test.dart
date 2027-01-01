import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/locator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;
  late DataService service;

  setUp(() async {
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    tempDir = await Directory.systemTemp.createTemp('pslab_save_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => tempDir.path);
    service = DataService();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await getIt.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<dynamic> header() => ['Timestamp', 'DateTime', 'Readings'];

  test('does not save a recording that has no samples', () async {
    final data = <List<dynamic>>[header()];
    service.writeMetaData('luxmeter', data);

    final file = await service.saveDataFile('luxmeter', 'empty', data, 'csv');

    expect(file, isNull);
    expect(
      tempDir.listSync(recursive: true).whereType<File>(),
      isEmpty,
    );
  });

  test('saves a recording with one sample', () async {
    final data = <List<dynamic>>[
      header(),
      [1700000000000, '2023-11-14 22:13:20.000', 12.5],
    ];
    service.writeMetaData('luxmeter', data);

    final file = await service.saveDataFile('luxmeter', 'one', data, 'csv');

    expect(file, isNotNull);
    expect(await file!.exists(), isTrue);
  });
}
