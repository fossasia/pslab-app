import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/multimeter_state_provider.dart';

class _FakeScienceLab extends Fake implements ScienceLab {}

class _FakeBoardStateProvider extends Fake implements BoardStateProvider {}

void main() {
  Future<MultimeterStateProvider> createProvider() async {
    await getIt.reset();
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    getIt.registerSingleton<ScienceLab>(_FakeScienceLab());
    getIt.registerSingleton<BoardStateProvider>(_FakeBoardStateProvider());
    final provider = MultimeterStateProvider();
    addTearDown(provider.dispose);
    return provider;
  }

  tearDown(() async => getIt.reset());

  testWidgets('skips 3-column playback rows without throwing', (tester) async {
    final provider = await createProvider();
    final initialValue = provider.value;
    final initialUnit = provider.unit;
    var playbackEnded = false;
    provider.onPlaybackEnd = () => playbackEnded = true;

    provider.startPlayback([
      ['multimeter', '2026-12-08', '10:00:00'],
      [1796704200000, '2026-12-08 10:00:00.000', 2],
      [1796704200200, '2026-12-08 10:00:00.200', 2],
      [1796704200400, '2026-12-08 10:00:00.400', 2, '4.50', 'V'],
    ]);

    expect(provider.value, initialValue);
    expect(provider.unit, initialUnit);

    await tester.pump(const Duration(seconds: 2));
    expect(provider.value, '4.50');
    expect(provider.unit, 'V');

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
    expect(playbackEnded, isTrue);
  });

  testWidgets('skips 4-column playback rows without throwing', (tester) async {
    final provider = await createProvider();
    final initialValue = provider.value;
    final initialUnit = provider.unit;
    var playbackEnded = false;
    provider.onPlaybackEnd = () => playbackEnded = true;

    provider.startPlayback([
      ['multimeter', '2026-12-08', '10:00:00'],
      [1796704200000, '2026-12-08 10:00:00.000', 2, '3.30'],
      [1796704200200, '2026-12-08 10:00:00.200', 2, '3.30'],
      [1796704200400, '2026-12-08 10:00:00.400', 2, '5.10', 'V'],
    ]);

    expect(provider.value, initialValue);
    expect(provider.unit, initialUnit);

    await tester.pump(const Duration(seconds: 2));
    expect(provider.value, '5.10');
    expect(provider.unit, 'V');

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
    expect(playbackEnded, isTrue);
  });
}
