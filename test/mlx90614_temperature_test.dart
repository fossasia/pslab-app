import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/communication/sensors/mlx90614.dart';
import 'package:pslab/providers/mlx90614_provider.dart';

class _ConnectedLab extends Fake implements ScienceLab {
  @override
  bool isConnected() => true;
}

class _TemperatureBus extends Fake implements I2C {
  int? shortRegister;
  bool disconnected = false;
  final words = {
    MLX90614.objTempRegister: 0x3ad2,
    MLX90614.ambTempRegister: 0x3a98,
  };

  @override
  Future<void> config(int frequency) async {}

  @override
  Future<List<int>> readBulk(
    int deviceAddress,
    int registerAddress,
    int bytesToRead,
  ) async {
    if (disconnected) throw Exception('Device not connected');
    if (deviceAddress != MLX90614.address || bytesToRead != 3) {
      throw ArgumentError("Unexpected MLX90614 bus request");
    }
    if (registerAddress == shortRegister) return [0];
    final word = words[registerAddress]!;
    return [word & 0xff, word >> 8, 0];
  }
}

void main() {
  testWidgets(
      'retains readings through invalid samples without compressing time',
      (tester) async {
    final bus = _TemperatureBus();
    final provider = MLX90614Provider();
    addTearDown(provider.dispose);
    await provider.initializeSensors(
      onError: fail,
      i2c: bus,
      scienceLab: _ConnectedLab(),
    );

    expect(provider.hasCurrentSample, isFalse);
    provider.toggleDataCollection();
    await tester.pump(const Duration(seconds: 1));
    expect(provider.hasCurrentSample, isTrue);
    expect(provider.objectTemperatureData, hasLength(1));

    final previous = provider.objectTemperature;
    bus.words[MLX90614.objTempRegister] = 0xbbd2;
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(provider.hasCurrentSample, isTrue);
      expect(provider.objectTemperature, previous);
      expect(provider.objectTemperatureData, hasLength(1));
      expect(provider.collectedReadings, 1);
    }

    bus.words[MLX90614.objTempRegister] = 0x3bd2;
    bus.shortRegister = MLX90614.ambTempRegister;
    await tester.pump(const Duration(seconds: 1));
    expect(provider.hasCurrentSample, isTrue);
    expect(provider.objectTemperature, previous);
    expect(provider.objectTemperatureData, hasLength(1));
    expect(provider.collectedReadings, 1);

    bus.shortRegister = null;
    await tester.pump(const Duration(seconds: 1));
    expect(provider.hasCurrentSample, isTrue);
    expect(provider.objectTemperatureData, hasLength(2));
    expect(provider.objectTemperatureData.map((point) => point.x), [1, 5]);
    expect(provider.collectedReadings, 2);

    final recoveredObject = provider.objectTemperature;
    final recoveredAmbient = provider.ambientTemperature;
    bus.disconnected = true;
    await tester.pump(const Duration(seconds: 1));
    expect(provider.hasCurrentSample, isFalse);
    expect(provider.objectTemperature, recoveredObject);
    expect(provider.ambientTemperature, recoveredAmbient);
    expect(provider.collectedReadings, 2);

    bus.disconnected = false;
    await tester.pump(const Duration(seconds: 1));
    expect(provider.hasCurrentSample, isTrue);
    expect(provider.objectTemperatureData.map((point) => point.x), [1, 5, 7]);
    provider.toggleDataCollection();
  });

  test('converts valid object and ambient temperature words', () async {
    final sensor = await MLX90614.create(_TemperatureBus(), _ConnectedLab());

    final sample = await sensor.getRawData();

    expect(sample['objectTemperature'], closeTo(28.0, 0.001));
    expect(sample['ambientTemperature'], closeTo(26.84, 0.001));
  });

  for (final register in [MLX90614.objTempRegister, MLX90614.ambTempRegister]) {
    test('rejects an error-flagged word from register $register', () async {
      final bus = _TemperatureBus();
      final sensor = await MLX90614.create(bus, _ConnectedLab());
      final previous = await sensor.getRawData();

      bus.words[MLX90614.objTempRegister] = 0x3bd2;
      bus.words[MLX90614.ambTempRegister] = 0x3b98;
      bus.words[register] = bus.words[register]! | 0x8000;

      await expectLater(sensor.getRawData(), throwsStateError);
      expect(sensor.objectTemperature, previous['objectTemperature']);
      expect(sensor.ambientTemperature, previous['ambientTemperature']);

      bus.words[register] = bus.words[register]! & 0x7fff;
      final recovered = await sensor.getRawData();
      expect(recovered['objectTemperature'], closeTo(33.12, 0.001));
      expect(recovered['ambientTemperature'], closeTo(31.96, 0.001));
    });
  }
}
