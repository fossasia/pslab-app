import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/analytics_class.dart';

void main() {
  // 1024 samples, as captured by the oscilloscope, and shorter captures that
  // remain after the trigger point.
  for (final start in [0, 100, 300, 450]) {
    for (final phase in [0.0, 1.0, 2.5, 4.0]) {
      test('sineFit from sample $start with phase $phase', () {
        final x = List<double>.generate(1024 - start, (i) => (i + start) * 2.0);
        final y = x
            .map((t) => 2 * sin(2 * pi * 5000 * t * 1e-6 + phase) + 0.5)
            .toList();
        final fit = AnalyticsClass().sineFit(x, y);
        expect(fit[0], closeTo(2, 1e-6));
        expect(fit[1], closeTo(5000, 1e-3));
        expect(fit[2], closeTo(0.5, 1e-6));
        // The phase is compared on the circle, where 360 equals 0.
        final difference = (fit[3] - phase * 180 / pi + 180) % 360 - 180;
        expect(difference, closeTo(0, 1e-3));
      });
    }
  }

  test('sineFit of a tone at the Nyquist frequency', () {
    final x = List<double>.generate(512, (i) => i * 2.0);
    final y = List<double>.generate(512, (i) => i.isEven ? 1.0 : -1.0);
    final fit = AnalyticsClass().sineFit(x, y);
    expect(fit[0], closeTo(1, 1e-6));
    expect(fit[1], closeTo(250000, 1e-3));
  });

  test('sineFit of less than a quarter period', () {
    final x = List<double>.generate(512, (i) => i * 1750 / 512);
    final y = x.map((t) => sin(2 * pi * 100 * t * 1e-6 + 0.3)).toList();
    final fit = AnalyticsClass().sineFit(x, y);
    expect(fit[0], closeTo(1, 1e-3));
    expect(fit[1], closeTo(100, 0.1));
  });

  test('sineFit of a very low frequency', () {
    final x = List<double>.generate(512, (i) => i * 1750 / 512);
    final y = x.map((t) => 2 * sin(2 * pi * 10 * t * 1e-6 + 0.3)).toList();
    final fit = AnalyticsClass().sineFit(x, y);
    expect(fit[0], closeTo(2, 1e-6));
    expect(fit[1], closeTo(10, 1e-6));
  });

  test('sineFit of three samples has no wave', () {
    final fit = AnalyticsClass().sineFit([0, 10, 20], [0, 1, 0]);
    expect(fit.sublist(0, 2), [0, 0]);
    expect(fit[2], closeTo(1 / 3, 1e-12));
  });

  test('sineFit finds a frequency below the peak of the spectrum', () {
    // 1.4 ms of a 100 Hz wave, which is a seventh of a period.
    final x = List<double>.generate(700, (i) => (i + 324) * 2.0);
    final y =
        x.map((t) => 2 * cos(2 * pi * 100 * (t - 1347) * 1e-6) + 0.5).toList();
    final fit = AnalyticsClass().sineFit(x, y);
    expect(fit[0], closeTo(2, 1e-6));
    expect(fit[1], closeTo(100, 1e-6));
    expect(fit[2], closeTo(0.5, 1e-6));
  });

  test('sineFit of a short piece of a 1 Hz wave with an offset', () {
    final x = List<double>.generate(512, (i) => i * 1750 / 512);
    final y = x.map((t) => 2 * sin(2 * pi * t * 1e-6 + 0.3) + 5).toList();
    final fit = AnalyticsClass().sineFit(x, y);
    expect(fit[0], closeTo(2, 1e-3));
    expect(fit[1], closeTo(1, 1e-3));
    expect(fit[2], closeTo(5, 1e-3));
  });

  test('sineFit of a single sample has no wave', () {
    expect(AnalyticsClass().sineFit([0], [1.5]), [0, 0, 1.5, 0]);
  });
}
