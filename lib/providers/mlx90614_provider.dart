import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/communication/science_lab.dart';
import '../communication/sensors/mlx90614.dart';
import '../l10n/app_localizations.dart';
import '../models/chart_data_points.dart';
import 'package:pslab/others/logger_service.dart';
import 'locator.dart';

class MLX90614Provider extends ChangeNotifier {
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();

  MLX90614? _mlx90614;
  Timer? _dataTimer;

  bool _isDisposed = false;
  bool _isFetching = false;
  bool _hasCurrentSample = false;
  bool _rejectingSamples = false;

  double _objectTemperature = 0.0;
  double _ambientTemperature = 0.0;

  final List<ChartDataPoint> _objectTemperatureData = [];
  final List<ChartDataPoint> _ambientTemperatureData = [];

  bool _isRunning = false;
  bool _isLooping = false;
  int _timegapMs = 1000;
  int _numberOfReadings = 100;
  int _collectedReadings = 0;

  double _currentTime = 0.0;
  static const int maxDataPoints = 1000;

  /// Whether the temperature cards have a pair to show.
  bool get hasCurrentSample => _hasCurrentSample;

  double get objectTemperature => _objectTemperature;
  double get ambientTemperature => _ambientTemperature;

  List<ChartDataPoint> get objectTemperatureData =>
      List.unmodifiable(_objectTemperatureData);
  List<ChartDataPoint> get ambientTemperatureData =>
      List.unmodifiable(_ambientTemperatureData);

  bool get isRunning => _isRunning;
  bool get isLooping => _isLooping;
  int get timegapMs => _timegapMs;
  int get numberOfReadings => _numberOfReadings;
  int get collectedReadings => _collectedReadings;

  MLX90614Provider();

  Future<void> initializeSensors({
    required Function(String) onError,
    required I2C? i2c,
    required ScienceLab? scienceLab,
  }) async {
    try {
      if (i2c == null || scienceLab == null) {
        onError(appLocalizations.pslabNotConnected);
        return;
      }

      if (!scienceLab.isConnected()) {
        onError(appLocalizations.pslabNotConnected);
        return;
      }

      _mlx90614 = await MLX90614.create(i2c, scienceLab);
      if (!_isDisposed) notifyListeners();
    } catch (e) {
      logger.e('Error initializing MLX90614: $e');
    }
  }

  void toggleDataCollection() {
    if (_isRunning) {
      _stopDataCollection();
    } else {
      _startDataCollection();
    }
  }

  void _startDataCollection() {
    if (_mlx90614 == null) return;

    _isRunning = true;
    _collectedReadings = 0;
    _isFetching = false;

    _dataTimer =
        Timer.periodic(Duration(milliseconds: _timegapMs), (timer) async {
      if (_isFetching || _isDisposed) return;
      _isFetching = true;
      _currentTime += _timegapMs / 1000.0;

      try {
        await _fetchSensorData();
        _collectedReadings++;

        if (!_isLooping && _collectedReadings >= _numberOfReadings) {
          _stopDataCollection();
        }

        if (_isLooping && _objectTemperatureData.length >= maxDataPoints) {
          _removeOldestDataPoints();
        }
      } on MLX90614InvalidTemperature catch (error) {
        if (!_rejectingSamples) {
          logger.w(error.message);
          _rejectingSamples = true;
        }
      } catch (e) {
        if (_hasCurrentSample) {
          _hasCurrentSample = false;
          if (!_isDisposed) notifyListeners();
        }
        String errorMsg = e.toString();
        if (errorMsg.contains("Expected")) {
          logger.w('MLX90614 dropped a frame. Skipping gracefully...');
        } else {
          logger.e('Error fetching sensor data: $e');
        }
      } finally {
        _isFetching = false;
      }
    });
    if (!_isDisposed) notifyListeners();
  }

  void _stopDataCollection() {
    _isRunning = false;
    _dataTimer?.cancel();
    _dataTimer = null;
    if (!_isDisposed) notifyListeners();
  }

  Future<void> _fetchSensorData() async {
    if (_mlx90614 == null || _isDisposed) return;

    try {
      final rawData = await _mlx90614!.getRawData();

      _hasCurrentSample = true;
      _rejectingSamples = false;
      _objectTemperature = rawData['objectTemperature'] ?? 0.0;
      _ambientTemperature = rawData['ambientTemperature'] ?? 0.0;

      _addDataPoint(_objectTemperatureData, _objectTemperature);
      _addDataPoint(_ambientTemperatureData, _ambientTemperature);

      if (!_isDisposed) notifyListeners();
    } on MLX90614InvalidTemperature {
      rethrow;
    } catch (e) {
      logger.e('Error in _fetchSensorData: $e');
      rethrow;
    }
  }

  void _addDataPoint(List<ChartDataPoint> dataList, double value) {
    dataList.add(ChartDataPoint(_currentTime, value));
    if (dataList.length > 50) {
      dataList.removeAt(0);
    }
  }

  void _removeOldestDataPoints() {
    const keepPoints = 800;

    if (_objectTemperatureData.length > keepPoints) {
      final removeCount = _objectTemperatureData.length - keepPoints;
      _objectTemperatureData.removeRange(0, removeCount);
      _ambientTemperatureData.removeRange(0, removeCount);
    }
  }

  void toggleLooping() {
    _isLooping = !_isLooping;
    if (!_isDisposed) notifyListeners();
  }

  void setTimegap(int timegapMs) {
    _timegapMs = timegapMs;

    if (_isRunning) {
      _stopDataCollection();
      _startDataCollection();
    }

    if (!_isDisposed) notifyListeners();
  }

  void setNumberOfReadings(int numberOfReadings) {
    _numberOfReadings = numberOfReadings;
    if (!_isDisposed) notifyListeners();
  }

  void clearData() {
    _hasCurrentSample = false;
    _rejectingSamples = false;
    _objectTemperatureData.clear();
    _ambientTemperatureData.clear();
    _objectTemperature = 0.0;
    _ambientTemperature = 0.0;
    _currentTime = 0.0;
    _collectedReadings = 0;
    if (!_isDisposed) notifyListeners();
  }

  bool get isCollectionComplete {
    return !_isLooping && _collectedReadings >= _numberOfReadings;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopDataCollection();
    super.dispose();
  }
}
