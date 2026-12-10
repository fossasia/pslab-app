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

  test('plots each transition when the board captures only rising edges', () {
    final channel = DigitalChannel(0)..mode = DigitalChannel.everyRisingEdge;
    channel.loadData(LinkedHashMap.of({'LA1': 1}), [64, 128, 192]);
    channel.generateAxes();

    provider.singleChannelRisingEdges(channel.getXAxis(), channel.getYAxis());

    expect(provider.dataSets.single, const [
      FlSpot(2, 2),
      FlSpot(2, 3),
      FlSpot(2, 2),
      FlSpot(3, 2),
      FlSpot(3, 3),
      FlSpot(3, 2),
    ]);
  });

  test('plots only rising transitions when the board captures every edge', () {
    final channel = DigitalChannel(0);
    channel.loadData(LinkedHashMap.of({'LA1': 1}), [64, 128, 192, 256]);
    channel.generateAxes();

    provider.singleChannelRisingEdges(channel.getXAxis(), channel.getYAxis());

    expect(provider.dataSets.single, const [
      FlSpot(2, 2),
      FlSpot(2, 3),
      FlSpot(2, 2),
      FlSpot(4, 2),
      FlSpot(4, 3),
      FlSpot(4, 2),
    ]);
  });

  test('plots each pulse captured in every fourth rising edge mode', () {
    final channel = DigitalChannel(0)
      ..mode = DigitalChannel.everyFourthRisingEdge;
    channel.loadData(LinkedHashMap.of({'LA1': 1}), [64, 128, 192]);
    channel.generateAxes();

    provider.plotChannel(
      'EVERY FOURTH RISING EDGE',
      channel.getXAxis(),
      channel.getYAxis(),
    );

    expect(provider.dataSets.single, const [
      FlSpot(2, 2),
      FlSpot(2, 3),
      FlSpot(2, 2),
      FlSpot(3, 2),
      FlSpot(3, 3),
      FlSpot(3, 2),
    ]);
  });
}
