import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/analytics_class.dart';

void main() {
  // 5 ms of a 1 kHz square wave, one sample per microsecond.
  final x = List<double>.generate(5000, (i) => i.toDouble());
  List<double> square(double high, double low, double duty) =>
      x.map((t) => (t + 100) % 1000 < 1000 * duty ? high : low).toList();

  for (final wave in [
    [3.0, -3.0, 0.5],
    [4.0, 3.0, 0.5],
    [-1.0, -3.0, 0.5],
    [3.0, -3.0, 0.25],
  ]) {
    test('squareFit of high, low, duty = $wave', () {
      final [high, low, duty] = wave;
      final fit = AnalyticsClass().squareFit(x, square(high, low, duty));
      expect(fit[0], closeTo((high - low) / 2, 1e-9));
      expect(fit[1], closeTo(1000, 1e-9));
      expect(fit[2], closeTo(900, 1e-9));
      expect(fit[3], closeTo(duty, 1e-9));
      expect(fit[4], closeTo((high + low) / 2, 1e-9));
    });
  }

  test('squareFit places sloped edges at the middle crossing', () {
    final period = [-3.0, -3.0, -1.0, 1.0, 3.0, 3.0, 3.0, 1.0, -1.0, -3.0];
    final y = List<double>.generate(100, (i) => period[i % period.length]);
    final fit = AnalyticsClass().squareFit(x.sublist(0, y.length), y);
    expect(fit[2], closeTo(3, 1e-9));
    expect(fit[3], closeTo(0.5, 1e-9));
  });

  test('squareFit ignores single spikes', () {
    final y = square(3, -3, 0.5);
    y[1200] = 20;
    y[2700] = -20;
    y.first = 20;
    y.last = 20;
    final fit = AnalyticsClass().squareFit(x, y);
    expect(fit[0], closeTo(3, 1e-9));
    expect(fit[1], closeTo(1000, 1e-9));
    expect(fit[3], closeTo(0.5, 1e-9));
  });

  test('squareFit ignores a spike to the high level at the end', () {
    final y = square(3, -3, 0.5);
    y.last = 3;
    final fit = AnalyticsClass().squareFit(x, y);
    expect(fit[1], closeTo(1000, 1e-9));
    expect(fit[3], closeTo(0.5, 1e-9));
  });

  test('squareFit keeps an edge after the first sample', () {
    final t = x.sublist(0, 512);
    final y = t.map((t) => (t + 299) % 300 < 150 ? 3.0 : -3.0).toList();
    final fit = AnalyticsClass().squareFit(t, y);
    expect(fit[1], closeTo(1e6 / 300, 1e-9));
    expect(fit[2], closeTo(1, 1e-9));
  });

  // Ten samples per period, so a duty cycle of 10% or 90% is one sample wide.
  for (final duty in [0.1, 0.9]) {
    test('squareFit keeps one sample wide pulses, duty $duty', () {
      final t = List<double>.generate(100, (i) => i * 100.0);
      final y =
          t.map((t) => (t + 300) % 1000 < 1000 * duty ? 3.0 : -3.0).toList();
      final fit = AnalyticsClass().squareFit(t, y);
      expect(fit[0], closeTo(3, 1e-9));
      expect(fit[1], closeTo(1000, 1e-9));
      expect(fit[3], closeTo(duty, 1e-9));
    });
  }

  test('squareFit gives no fit for uneven spikes on a flat signal', () {
    final t = List<double>.generate(500, (i) => i * 100.0);
    final y = List<double>.filled(500, 1.0);
    for (final i in [37, 140, 151, 290, 430]) {
      y[i] = 20;
    }
    expect(AnalyticsClass().squareFit(t, y), isEmpty);
  });

  test('squareFit of an empty signal is empty', () {
    expect(AnalyticsClass().squareFit([], []), isEmpty);
  });

  test('squareFit of a flat signal is empty', () {
    expect(AnalyticsClass().squareFit(x, List.filled(x.length, 1.0)), isEmpty);
  });
}
