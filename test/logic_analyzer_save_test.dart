import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/handler/base.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/science_lab_common.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/logic_analyzer_config_provider.dart';
import 'package:pslab/providers/logic_analyzer_state_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await getIt.reset();
    registerAppLocalizations(lookupAppLocalizations(const Locale('en')));
    final handler = CommunicationHandler();
    getIt.registerSingleton<CommunicationHandler>(handler);
    getIt.registerSingleton<ScienceLabCommon>(ScienceLabCommon(handler));
    getIt.registerSingleton<ScienceLab>(
        getIt.get<ScienceLabCommon>().getScienceLab());
    getIt.registerSingleton<BoardStateProvider>(BoardStateProvider());
  });

  LogicAnalyzerStateProvider makeProvider() {
    final provider = LogicAnalyzerStateProvider();
    final config = LogicAnalyzerConfigProvider()
      ..updateIncludeLocationData(false);
    provider.setConfigProvider(config);
    return provider;
  }

  test('saves a capture when no PSLab board is connected', () async {
    final provider = makeProvider();
    provider.dataSets = [
      [const FlSpot(0, 0), const FlSpot(1, 1)],
    ];
    provider.analysisChannelNames = ['LA1'];
    provider.analysisEdgesNames = ['EVERY EDGE'];

    expect(await provider.logData(), isTrue);
    expect(provider.recordedData, hasLength(2));
    expect(provider.recordedData[1][2], provider.dataSets);
    expect(provider.recordedData[1][5], ['LA1']);
  });

  test('does not save when there is no capture', () async {
    final provider = makeProvider();
    expect(await provider.logData(), isFalse);
    expect(provider.recordedData, isEmpty);
  });
}
