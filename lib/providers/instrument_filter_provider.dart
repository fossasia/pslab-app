import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:light/light.dart';

import '../others/logger_service.dart';

enum HardwareMode {
  all,
  inbuiltSensors,
}

class HardwareFilterProvider with ChangeNotifier {
  static const String _prefKey = 'selected_hardware_filter_mode';

  HardwareMode _currentMode = HardwareMode.all;
  bool _hasCheckedSensors = false;

  final Map<String, bool> _sensorAvailability = {
    '/luxmeter': false,
    '/accelerometer': false,
    '/barometer': false,
    '/compass': false,
    '/gyroscope': false,
    '/thermometer': false,
    '/soundmeter': true,
  };

  HardwareMode get currentMode => _currentMode;
  Map<String, bool> get sensorAvailability => _sensorAvailability;

  bool _userSelectedMode = false;
  late final Future<void> initialized;

  final Future<List<bool>> Function()? _sensorProbe;

  /// [sensorProbe] replaces the real sensor check, for tests. It returns
  /// availability in the order: accelerometer, gyroscope, compass,
  /// barometer, luxmeter.
  HardwareFilterProvider({
    Future<List<bool>> Function()? sensorProbe,
  }) : _sensorProbe = sensorProbe {
    initialized = _loadSavedMode();
  }

  Future<void> _loadSavedMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.get(_prefKey);
      if (_userSelectedMode ||
          saved is! int ||
          saved < 0 ||
          saved >= HardwareMode.values.length) {
        return;
      }
      final mode = HardwareMode.values[saved];
      if (mode == _currentMode) {
        return;
      }
      _currentMode = mode;
      notifyListeners();
      if (mode == HardwareMode.inbuiltSensors && !_hasCheckedSensors) {
        await _checkDeviceSensorsDynamically();
      }
    } catch (e) {
      logger.d(e);
    }
  }

  Future<void> setHardwareMode(HardwareMode mode) async {
    _userSelectedMode = true;
    if (_currentMode == mode) {
      // Nothing to notify or probe, but the choice still has to be stored: a
      // restore that is still pending would otherwise keep the previous value
      // and bring it back on the next start.
      await _persistMode(mode);
      return;
    }
    _currentMode = mode;
    notifyListeners();

    await _persistMode(mode);
    if (_currentMode == HardwareMode.inbuiltSensors && !_hasCheckedSensors) {
      await _checkDeviceSensorsDynamically();
    }
  }

  Future<void> _persistMode(HardwareMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefKey, mode.index);
  }

  Future<void> _checkDeviceSensorsDynamically() async {
    if (_hasCheckedSensors) {
      return;
    }

    try {
      final results = await (_sensorProbe?.call() ??
          Future.wait([
            _isStreamActive(accelerometerEventStream(), 'accelerometer'),
            _isStreamActive(gyroscopeEventStream(), 'gyroscope'),
            _isStreamActive(magnetometerEventStream(), 'compass'),
            _isStreamActive(barometerEventStream(), 'barometer'),
            _isStreamActive(Light().lightSensorStream, 'luxmeter'),
          ]));

      _sensorAvailability['/accelerometer'] = results[0];
      _sensorAvailability['/gyroscope'] = results[1];
      _sensorAvailability['/compass'] = results[2];
      _sensorAvailability['/barometer'] = results[3];
      _sensorAvailability['/luxmeter'] = results[4];

      _hasCheckedSensors = true;
      notifyListeners();
    } catch (e) {
      logger.d(e);
    }
  }

  Future<bool> _isStreamActive(Stream<dynamic> stream, String name) {
    final completer = Completer<bool>();
    StreamSubscription<dynamic>? subscription;
    Timer? timer;

    // Cancel the subscription as well as the wait: a stream that never emits or
    // errors would otherwise stay listened to for the lifetime of the provider.
    void finish(bool active) {
      if (completer.isCompleted) {
        return;
      }
      timer?.cancel();
      unawaited(subscription?.cancel());
      completer.complete(active);
    }

    timer = Timer(const Duration(seconds: 2), () => finish(false));
    subscription = stream.listen(
      (_) => finish(true),
      onError: (Object _) => finish(false),
      onDone: () => finish(false),
      cancelOnError: true,
    );
    return completer.future;
  }
}
