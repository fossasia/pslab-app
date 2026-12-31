import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/others/wave_generator_constants.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/wave_generator_state_provider.dart';

class _FakeBoardStateProvider extends Fake implements BoardStateProvider {}

void main() {
  late WaveGeneratorStateProvider provider;

  setUp(() {
    getIt.registerSingleton<BoardStateProvider>(_FakeBoardStateProvider());
    provider = WaveGeneratorStateProvider();
  });

  tearDown(() async {
    await getIt.reset();
  });

  test('parseWave preserves WaveConst.amplitude for saved analog waves', () {
    final constants = WaveGeneratorConstants();
    constants.wave[WaveConst.wave1]![WaveConst.frequency] = 1500;
    constants.wave[WaveConst.wave1]![WaveConst.amplitude] = 12;
    constants.wave[WaveConst.wave2]![WaveConst.phase] = 90;
    constants.wave[WaveConst.wave2]![WaveConst.frequency] = 800;
    constants.wave[WaveConst.wave2]![WaveConst.amplitude] = 25;

    final parsed = provider.parseWave(constants.wave.toString());

    expect(parsed[WaveConst.wave1]![WaveConst.amplitude], 12);
    expect(parsed[WaveConst.wave1]!.containsKey(WaveConst.wave1), isFalse);
    expect(parsed[WaveConst.wave2]![WaveConst.amplitude], 25);
    expect(parsed[WaveConst.wave2]!.containsKey(WaveConst.wave1), isFalse);
    expect(parsed[WaveConst.wave1]![WaveConst.frequency], 1500);
    expect(parsed[WaveConst.wave2]![WaveConst.phase], 90);

    provider.waveGeneratorConstants.wave = parsed;
    final peak = provider
        .getSamplePoints(false)
        .map((spot) => spot.y.abs())
        .reduce(math.max);
    expect(peak, closeTo(1.2, 0.01));
  });

  test('parseWave still maps legacy WaveConst.offset to WaveConst.amplitude',
      () {
    final parsed = provider.parseWave(
      '{WaveConst.wave1: {WaveConst.frequency: 1000, WaveConst.offset: 18, WaveConst.waveType: 1}}',
    );

    expect(parsed[WaveConst.wave1]![WaveConst.amplitude], 18);
  });
}
