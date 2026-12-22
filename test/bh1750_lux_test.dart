import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/communication/sensors/bh1750.dart';

class _LightBus extends Fake implements I2C {
  final List<int> written = [];

  // 0x012C = 300 counts
  final List<int> reading = [0x01, 0x2c];

  @override
  Future<void> writeBulk(int deviceAddress, List<int> data) async {
    written.addAll(data);
  }

  @override
  Future<List<int>> simpleRead(int address, int numBytes) async => reading;
}

void main() {
  test('halves the counts in the default H-resolution mode 2', () async {
    final bus = _LightBus();
    final sensor = BH1750(bus);

    expect(bus.written, [BH1750.res500mLx]);
    expect(await sensor.getRaw(), closeTo(125.0, 1e-9));
  });

  test('keeps mode 2 when the lux meter passes its default gain', () async {
    final bus = _LightBus();
    final sensor = BH1750(bus);

    // The lux meter calls setRange("${sensorGain}mLx") and sensorGain is 1.
    sensor.setRange("1mLx");

    expect(bus.written, [BH1750.res500mLx]);
    expect(await sensor.getRaw(), closeTo(125.0, 1e-9));
  });

  test('uses counts / 1.2 in H-resolution and L-resolution modes', () async {
    final bus = _LightBus();
    final sensor = BH1750(bus);

    sensor.setRange("1000mLx");
    expect(bus.written.last, BH1750.res1000mLx);
    expect(await sensor.getRaw(), closeTo(250.0, 1e-9));

    sensor.setRange("4000mLx");
    expect(bus.written.last, BH1750.res4000mLx);
    expect(await sensor.getRaw(), closeTo(250.0, 1e-9));

    sensor.setRange("500mLx");
    expect(bus.written.last, BH1750.res500mLx);
    expect(await sensor.getRaw(), closeTo(125.0, 1e-9));
  });
}
