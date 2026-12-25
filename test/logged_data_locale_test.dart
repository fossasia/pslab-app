import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations_en.dart';
import 'package:pslab/l10n/app_localizations_hi.dart';
import 'package:pslab/l10n/app_localizations_it.dart';
import 'package:pslab/view/logged_data_screen.dart';

void main() {
  for (final l10n in [
    AppLocalizationsEn(),
    AppLocalizationsHi(),
    AppLocalizationsIt(),
  ]) {
    test('resolves all playable instruments for locale "${l10n.localeName}"',
        () {
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.soundMeter.toLowerCase(), l10n),
        PlayableInstrument.soundMeter,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.oscilloscope.toLowerCase(), l10n),
        PlayableInstrument.oscilloscope,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.logicAnalyzer.toLowerCase(), l10n),
        PlayableInstrument.logicAnalyzer,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.compass.toLowerCase(), l10n),
        PlayableInstrument.compass,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.compassTitle.toLowerCase(), l10n),
        PlayableInstrument.compass,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.thermometer.toLowerCase(), l10n),
        PlayableInstrument.thermometer,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.thermometerTitle.toLowerCase(), l10n),
        PlayableInstrument.thermometer,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.oledDisplayTitle.toLowerCase(), l10n),
        PlayableInstrument.oledDisplay,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            '  ${l10n.gasSensor.toUpperCase()}  ', l10n),
        PlayableInstrument.gasSensor,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.barometer.toLowerCase(), l10n),
        PlayableInstrument.barometer,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.gyroscope.toLowerCase(), l10n),
        PlayableInstrument.gyroscope,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.powerSource.toLowerCase(), l10n),
        PlayableInstrument.powerSource,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.luxMeter.toLowerCase(), l10n),
        PlayableInstrument.luxMeter,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.waveGenerator.toLowerCase(), l10n),
        PlayableInstrument.waveGenerator,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.multimeter.toLowerCase(), l10n),
        PlayableInstrument.multimeter,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.accelerometer.toLowerCase(), l10n),
        PlayableInstrument.accelerometer,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument(
            l10n.roboticArmTitle.toLowerCase(), l10n),
        isNull,
      );
      expect(
        LoggedDataScreen.resolvePlayableInstrument('unknown', l10n),
        isNull,
      );
    });
  }
}
