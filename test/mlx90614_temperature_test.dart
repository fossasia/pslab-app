import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/communication/sensors/mlx90614.dart';

class _ConnectedLab extends Fake implements ScienceLab {
  @override
  bool isConnected() => true;
}

class _TemperatureBus extends Fake implements I2C {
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
    expect(deviceAddress, MLX90614.address);
    expect(bytesToRead, 3);
    final word = words[registerAddress]!;
    return [word & 0xff, word >> 8, 0];
  }
}

void main() {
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
