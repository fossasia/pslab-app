import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/hal/hardware_board.dart';
import 'package:pslab/hal/power_source_interface.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/power_source_state_provider.dart';

class _FakeScienceLab extends Fake implements ScienceLab {}

class _FakePowerSource extends Fake implements PowerSourceInterface {
  _FakePowerSource({required this.isPsuSupported});

  @override
  final bool isPsuSupported;

  int setterCalls = 0;
  double? lastPsuVoltage;

  @override
  Future<void> setPV1(double voltage) async => setterCalls++;

  @override
  Future<void> setPV2(double voltage) async => setterCalls++;

  @override
  Future<void> setPV3(double voltage) async => setterCalls++;

  @override
  Future<void> setPCS(double current) async => setterCalls++;

  @override
  Future<void> setPsuVoltage(double voltage) async {
    setterCalls++;
    lastPsuVoltage = voltage;
  }
}

class _FakeHardwareBoard extends Fake implements HardwareBoard {
  _FakeHardwareBoard(this.powerSource);

  @override
  final PowerSourceInterface powerSource;
}

class _FakeBoardStateProvider extends Fake implements BoardStateProvider {
  _FakeBoardStateProvider(this.activeBoard);

  @override
  HardwareBoard? activeBoard;
}

void main() {
  late _FakePowerSource powerSource;

  Future<PowerSourceStateProvider> registerProvider({
    required bool isPsuSupported,
  }) async {
    await getIt.reset();
    powerSource = _FakePowerSource(isPsuSupported: isPsuSupported);
    getIt.registerSingleton<ScienceLab>(_FakeScienceLab());
    getIt.registerSingleton<BoardStateProvider>(
      _FakeBoardStateProvider(_FakeHardwareBoard(powerSource)),
    );
    final provider = PowerSourceStateProvider();
    addTearDown(provider.dispose);
    return provider;
  }

  tearDown(() async => getIt.reset());

  testWidgets('non-Labrador skips 3-, 4-, and 5-column playback rows safely', (
    tester,
  ) async {
    final provider = await registerProvider(isPsuSupported: false);
    var playbackEnded = false;
    provider.onPlaybackEnd = () => playbackEnded = true;

    provider.startPlayback([
      ['power source', '2026-12-08', '10:00:00'],
      ['Timestamp', 'DateTime', 'PV1', 'PV2', 'PV3', 'PCS'],
      [1796704200000, '2026-12-08 10:00:00.000', 1.5],
      [1796704200200, '2026-12-08 10:00:00.200', 1.5, 2.0],
      [1796704200400, '2026-12-08 10:00:00.400', 1.5, 2.0, 2.5],
      [1796704200600, '2026-12-08 10:00:00.600', 1.0, 2.0, 1.98, 0.65],
    ]);

    expect(provider.voltagePV1, -5.00);
    expect(provider.voltagePV2, -3.30);
    expect(provider.voltagePV3, 0.00);
    expect(provider.currentPCS, 0.00);
    expect(powerSource.setterCalls, 0);

    await tester.pump(const Duration(milliseconds: 200));
    expect(powerSource.setterCalls, 0);

    await tester.pump(const Duration(milliseconds: 200));
    expect(powerSource.setterCalls, 0);

    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.voltagePV1, closeTo(1.0, 1e-9));
    expect(provider.voltagePV2, closeTo(2.0, 1e-9));
    expect(provider.voltagePV3, closeTo(1.98, 1e-9));
    expect(provider.currentPCS, closeTo(0.65, 1e-9));
    expect(powerSource.setterCalls, 4);

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
    expect(playbackEnded, isTrue);
  });

  testWidgets('Labrador plays 3-column rows and skips 2-column rows', (
    tester,
  ) async {
    final provider = await registerProvider(isPsuSupported: true);
    var playbackEnded = false;
    provider.onPlaybackEnd = () => playbackEnded = true;

    provider.startPlayback([
      ['power source', '2026-12-08', '10:00:00'],
      ['Timestamp', 'DateTime', 'PSU_V'],
      [1796704200000, '2026-12-08 10:00:00.000'],
      [1796704200200, '2026-12-08 10:00:00.200', 5.25],
    ]);

    expect(powerSource.setterCalls, 0);

    await tester.pump(const Duration(milliseconds: 200));
    expect(provider.voltagePSU, 5.25);
    expect(powerSource.lastPsuVoltage, 5.25);
    expect(powerSource.setterCalls, 1);

    await tester.pump(const Duration(seconds: 1));
    expect(provider.isPlayingBack, isFalse);
    expect(playbackEnded, isTrue);
  });

  testWidgets('calls onPlaybackEnd for a header-only recording', (
    tester,
  ) async {
    final provider = await registerProvider(isPsuSupported: false);
    var playbackEnded = false;
    provider.onPlaybackEnd = () => playbackEnded = true;

    provider.startPlayback([
      ['power source', '2026-12-08', '10:00:00'],
      ['Timestamp', 'DateTime', 'PV1', 'PV2', 'PV3', 'PCS'],
    ]);

    expect(provider.isPlayingBack, isFalse);
    expect(playbackEnded, isTrue);
  });
}
