import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/providers/instrument_filter_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const prefKey = 'selected_hardware_filter_mode';

  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults to all when nothing is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = HardwareFilterProvider();
    await provider.initialized;
    expect(provider.currentMode, HardwareMode.all);
  });

  test('restores the saved mode on start', () async {
    SharedPreferences.setMockInitialValues({
      prefKey: HardwareMode.inbuiltSensors.index,
    });
    var probed = false;
    final provider = HardwareFilterProvider(
      sensorProbe: () async {
        probed = true;
        return [true, false, true, false, true];
      },
    );
    await provider.initialized;
    expect(provider.currentMode, HardwareMode.inbuiltSensors);
    expect(probed, isTrue);
    expect(provider.sensorAvailability['/accelerometer'], isTrue);
    expect(provider.sensorAvailability['/gyroscope'], isFalse);
  });

  test('falls back to all for an invalid saved value', () async {
    SharedPreferences.setMockInitialValues({prefKey: 99});
    final provider = HardwareFilterProvider();
    await provider.initialized;
    expect(provider.currentMode, HardwareMode.all);
  });

  test('falls back to all for a saved value of the wrong type', () async {
    SharedPreferences.setMockInitialValues({prefKey: 'inbuiltSensors'});
    final provider = HardwareFilterProvider();
    await provider.initialized;
    expect(provider.currentMode, HardwareMode.all);
  });

  test('a user selection made before restore finishes is kept', () async {
    SharedPreferences.setMockInitialValues({
      prefKey: HardwareMode.inbuiltSensors.index,
    });
    final provider = HardwareFilterProvider(
      sensorProbe: () async => [true, true, true, true, true],
    );
    await provider.setHardwareMode(HardwareMode.all);
    await provider.initialized;
    expect(provider.currentMode, HardwareMode.all);
  });
}
