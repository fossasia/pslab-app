import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/sensors/tsl2561.dart';

void main() {
  double lux(int ch0, int ch1, int gain, int timing) =>
      TSL2561.calculateLux(ch0, ch1, gain: gain, timing: timing);

  test('applies the datasheet formula at 402 ms and 16x gain', () {
    // CH1/CH0 = 0.2: 0.0304 * 1000 - 0.062 * 1000 * 0.2^1.4
    expect(lux(1000, 200, TSL2561.gain16X, TSL2561.integrationTime402Ms),
        closeTo(23.886, 0.001));
    // CH1/CH0 = 0.55: 0.0224 * 1000 - 0.031 * 550
    expect(lux(1000, 550, TSL2561.gain16X, TSL2561.integrationTime402Ms),
        closeTo(5.35, 1e-9));
  });

  test('gives the same lux for the same light at any gain', () {
    final at16x = lux(1600, 320, TSL2561.gain16X, TSL2561.integrationTime402Ms);
    final at1x = lux(100, 20, TSL2561.gain0X, TSL2561.integrationTime402Ms);
    expect(at1x, closeTo(at16x, 1e-9));
  });

  test('gives the same lux for the same light at any integration time', () {
    final at402 = lux(3220, 644, TSL2561.gain16X, TSL2561.integrationTime402Ms);
    final at101 = lux(810, 162, TSL2561.gain16X, TSL2561.integrationTime101Ms);
    final at13 = lux(110, 22, TSL2561.gain16X, TSL2561.integrationTime13Ms);
    expect(at101, closeTo(at402, 1e-9));
    expect(at13, closeTo(at402, 1e-9));
  });

  test('returns 0 for no light or mostly infrared light', () {
    expect(lux(0, 0, TSL2561.gain16X, TSL2561.integrationTime101Ms), 0.0);
    expect(lux(100, 200, TSL2561.gain16X, TSL2561.integrationTime101Ms), 0.0);
  });
}
