import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/communication/sensors/hmc5883l.dart';

class _ConnectedLab extends Fake implements ScienceLab {
  @override
  bool isConnected() => true;
}

class _QmcBus extends Fake implements I2C {
  final writes = <List<int>>[];

  @override
  Future<void> write(
      int deviceAddress, List<int> data, int registerAddress) async {
    writes.add([deviceAddress, registerAddress, ...data]);
  }

  @override
  Future<List<int>> readBulk(
    int deviceAddress,
    int registerAddress,
    int bytesToRead,
  ) async {
    if (deviceAddress != 44) return List.filled(6, 255);
    // 3750, -3750 and 1875 counts, LSB first.
    return [0xA6, 0x0E, 0x5A, 0xF1, 0x53, 0x07];
  }
}

void main() {
  test('QMC5883P is set to 8 G and read at 3750 LSB/G', () async {
    final bus = _QmcBus();
    final sensor = await HMC5883L.create(bus, _ConnectedLab());

    final range = bus.writes.indexWhere((w) => w[0] == 44 && w[1] == 0x0B);
    final mode = bus.writes.indexWhere((w) => w[0] == 44 && w[1] == 0x0A);
    expect(range, isNot(-1), reason: 'CONTROL2 (range) is never written');
    expect(bus.writes[range].sublist(2), [0x08]);
    expect(range, lessThan(mode), reason: 'range must be set before mode');

    expect(await sensor.getRaw(), [1.0, -1.0, 0.5]);
  });
}
