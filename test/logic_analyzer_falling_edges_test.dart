import 'dart:collection';
import 'dart:ui';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/digitalChannel/digital_channel.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/logic_analyzer_state_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LogicAnalyzerStateProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    setupLocator();
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    provider = LogicAnalyzerStateProvider()..currentChannel = 1;
  });

  tearDown(() async {
    provider.dispose();
    await getIt.reset();
  });

  test('plots each edge captured in every falling edge mode', () {
    final channel = DigitalChannel(0)..mode = DigitalChannel.everyFallingEdge;
    channel.loadData(LinkedHashMap.of({'LA1': 0}), [64, 128, 192, 256, 320]);
    channel.generateAxes();

    provider.plotChannel(
      'EVERY FALLING EDGE',
      channel.getXAxis(),
      channel.getYAxis(),
    );

    expect(provider.dataSets.single, const [
      FlSpot(2, 3),
      FlSpot(2, 2),
      FlSpot(2, 3),
      FlSpot(3, 3),
      FlSpot(3, 2),
      FlSpot(3, 3),
      FlSpot(4, 3),
      FlSpot(4, 2),
      FlSpot(4, 3),
      FlSpot(5, 3),
      FlSpot(5, 2),
      FlSpot(5, 3),
    ]);
  });
}
