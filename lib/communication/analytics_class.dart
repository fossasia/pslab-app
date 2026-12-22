import 'dart:math';

import 'package:data/data.dart';

class SpectrumBin {
  const SpectrumBin({required this.frequency, required this.magnitude});

  final double frequency;
  final double magnitude;
}

class AnalyticsClass {
  List<SpectrumBin> frequencySpectrum(
    List<double> samples, {
    required double samplingRate,
  }) {
    if (!samplingRate.isFinite || samplingRate <= 0) {
      throw ArgumentError.value(samplingRate, 'samplingRate');
    }
    if (samples.length < 2) return [];

    final length = samples.length;
    final transformed = fft(samples.map((sample) => Complex(sample)).toList());
    final binCount = transformed.length ~/ 2 + 1;

    return List.generate(binCount, (index) {
      double magnitude = transformed[index].abs() / length;
      final isNyquist = transformed.length.isEven && index == length ~/ 2;
      if (index != 0 && !isNyquist) magnitude *= 2;

      return SpectrumBin(
        frequency: index * samplingRate / transformed.length,
        magnitude: magnitude,
      );
    });
  }

  //---------------------------- Sine Fit ---------------------------------//
  /// Returns [amplitude, frequency in Hz, offset, phase in degrees] of the sine
  /// wave that fits [yReal] best, where [xReal] is in microseconds and evenly
  /// spaced. The phase refers to x = 0.
  List<double> sineFit(List<double> xReal, List<double> yReal) {
    int n = xReal.length;
    // Not enough samples for a frequency, an amplitude, a phase and an offset.
    if (n < 4) return [0, 0, n == 0 ? 0 : yReal.arithmeticMean(), 0];
    double mean = yReal.arithmeticMean();
    double step = (xReal.last - xReal.first) / (n - 1);

    // The FFT pads the signal to a power of two, so the width of a bin follows
    // from the length of the spectrum and not from n.
    List<Complex> spectrum = fft(yReal.map((y) => Complex(y - mean)).toList());
    int peak = 1;
    for (int i = 2; i <= spectrum.length / 2; i++) {
      if (spectrum[i].abs() > spectrum[peak].abs()) peak = i;
    }

    // Search around the peak for the frequency with the smallest error.
    double width = 1 / (n * step);
    double low = max(peak / (spectrum.length * step) - width, width / 20);
    double nyquist = 0.5 / step;
    double spacing = 2 * width / 40;
    double frequency = low;
    List<double> best = _fitAtFrequency(xReal, yReal, low);
    for (int i = 1; i <= 40; i++) {
      List<double> fit =
          _fitAtFrequency(xReal, yReal, min(low + i * spacing, nyquist));
      if (fit[3] < best[3]) {
        best = fit;
        frequency = min(low + i * spacing, nyquist);
      }
    }
    // A capture shorter than one period has no clear peak in the spectrum, so
    // the true frequency can be below the search range. Go on downwards as long
    // as the fit gets better.
    if (frequency == low) {
      while (frequency - spacing > 0) {
        List<double> fit = _fitAtFrequency(xReal, yReal, frequency - spacing);
        if (fit[3] >= best[3]) break;
        best = fit;
        frequency -= spacing;
      }
    }
    for (int i = 0; i < 40; i++) {
      spacing /= 2;
      for (double candidate in [frequency - spacing, frequency + spacing]) {
        if (candidate <= 0 || candidate > nyquist) continue;
        List<double> fit = _fitAtFrequency(xReal, yReal, candidate);
        if (fit[3] < best[3]) {
          best = fit;
          frequency = candidate;
        }
      }
    }

    double a = best[0];
    double b = best[1];
    double phase = atan2(b, a) * 180 / pi;
    return [
      sqrt(a * a + b * b),
      1e6 * frequency,
      best[2],
      (phase + 360) % 360,
    ];
  }

  /// Linear least squares fit of a * sin(wx) + b * cos(wx) + offset, returned
  /// as [a, b, offset, sum of the squared errors].
  List<double> _fitAtFrequency(
      List<double> x, List<double> y, double frequency) {
    int n = x.length;
    List<double> sine = List<double>.filled(n, 0);
    List<double> cosine = List<double>.filled(n, 0);
    double sumS = 0, sumC = 0, sumY = 0;
    for (int i = 0; i < n; i++) {
      double angle = 2 * pi * frequency * x[i];
      sine[i] = sin(angle);
      cosine[i] = cos(angle);
      sumS += sine[i];
      sumC += cosine[i];
      sumY += y[i];
    }
    double meanS = sumS / n, meanC = sumC / n, meanY = sumY / n;

    // Take the means off first, which removes the offset from the normal
    // equations without subtracting large, nearly equal sums. Those lose most
    // of their digits for a short piece of a slow wave.
    double m11 = 0, m22 = 0, m12 = 0, r1 = 0, r2 = 0;
    for (int i = 0; i < n; i++) {
      double ds = sine[i] - meanS;
      double dc = cosine[i] - meanC;
      double dy = y[i] - meanY;
      m11 += ds * ds;
      m22 += dc * dc;
      m12 += ds * dc;
      r1 += ds * dy;
      r2 += dc * dy;
    }
    double det = m11 * m22 - m12 * m12;
    double a = 0;
    double b = 0;
    // Relative to m11 and m22, as both are small at low frequencies. The sine
    // term is only rounding noise at the Nyquist frequency.
    if (m11 > 1e-12 * n && det > 1e-9 * m11 * m22) {
      a = (r1 * m22 - r2 * m12) / det;
      b = (r2 * m11 - r1 * m12) / det;
    } else if (m22 > 0) {
      // At the Nyquist frequency the sine term vanishes at every sample.
      b = r2 / m22;
    }
    double offset = meanY - a * meanS - b * meanC;

    double error = 0;
    for (int i = 0; i < n; i++) {
      double residual =
          (y[i] - meanY) - a * (sine[i] - meanS) - b * (cosine[i] - meanC);
      error += residual * residual;
    }
    return [a, b, offset, error];
  }

  //---------------------------- Square Fit ---------------------------------//
  /// Returns [amplitude, frequency in Hz, time of the first rising edge,
  /// duty cycle, offset] for [xReal] in microseconds, or an empty list if the
  /// signal does not have two rising edges.
  List<double> squareFit(List<double> xReal, List<double> yReal) {
    if (yReal.isEmpty) return [];
    // A median of three samples removes single spikes and keeps the edges.
    List<double> y = List.of(yReal);
    for (int i = 1; i < y.length - 1; i++) {
      double a = yReal[i - 1], b = yReal[i], c = yReal[i + 1];
      y[i] = max(min(a, b), min(max(a, b), c));
    }
    // An edge at the last sample has nothing after it to confirm it. The first
    // sample is kept if it is in range, as it can show an edge next to it.
    if (y.length > 2) {
      List<double> inner = y.sublist(1, y.length - 1);
      if (y.first > inner.reduce(max) || y.first < inner.reduce(min)) {
        y.first = y[1];
      }
      y.last = y[y.length - 2];
    }
    List<double> fit = _squareFitOf(xReal, y, false);
    if (fit.isNotEmpty) return fit;
    // The median also removes pulses that are one sample wide, which a wave
    // with a very short or long duty cycle has. Use the signal as it is then,
    // but only if the edges are evenly spaced, which spikes are not.
    return _squareFitOf(xReal, yReal, true);
  }

  List<double> _squareFitOf(
      List<double> xReal, List<double> y, bool needEvenEdges) {
    double mx = y.reduce(max);
    double mn = y.reduce(min);
    double middle = (mx + mn) / 2;
    // Hysteresis, so that noise around the middle is not counted as an edge.
    double margin = (mx - mn) / 4;

    List<int> risingEdges = [];
    bool? isHigh;
    int crossing = 0;
    for (int i = 0; i < y.length; i++) {
      // The edge is where the middle is crossed, not where it is confirmed.
      if (i > 0 && y[i - 1] <= middle && y[i] > middle) crossing = i;
      if (y[i] > middle + margin) {
        if (isHigh == false) risingEdges.add(crossing);
        isHigh = true;
      } else if (y[i] < middle - margin) {
        isHigh = false;
      }
    }
    if (risingEdges.length < 2) return [];
    if (needEvenEdges) {
      if (risingEdges.length < 3) return [];
      List<int> gaps = [
        for (int i = 1; i < risingEdges.length; i++)
          risingEdges[i] - risingEdges[i - 1]
      ];
      if (gaps.reduce(max) - gaps.reduce(min) > 1) return [];
    }

    // Average the levels and the duty cycle over whole periods.
    int first = risingEdges.first;
    int last = risingEdges.last;
    double sumHigh = 0;
    double sumLow = 0;
    int countHigh = 0;
    int countLow = 0;
    for (int i = first; i < last; i++) {
      if (y[i] > middle) {
        sumHigh += y[i];
        countHigh++;
      } else {
        sumLow += y[i];
        countLow++;
      }
    }
    double high = sumHigh / countHigh;
    double low = sumLow / countLow;
    double period = (xReal[last] - xReal[first]) / (risingEdges.length - 1);

    return [
      (high - low) / 2,
      1e6 / period,
      xReal[first],
      countHigh / (last - first),
      (high + low) / 2,
    ];
  }

  double findSignalFrequency(List<double> voltage, double samplingInterval) {
    int voltageLength = voltage.length;
    List<double> frequency;
    List<double> amplitude;
    int index = 0;
    double max = 0;
    List<Complex> complex;

    double voltageMean = voltage.arithmeticMean();
    for (int i = 0; i < voltageLength; i++) {
      voltage[i] = voltage[i] - voltageMean;
    }
    frequency = fftFrequency(voltageLength, samplingInterval)
        .sublist(0, (voltageLength / 2).round());
    complex = fft(voltage.map((x) => Complex(x)).toList());
    amplitude = List<double>.filled((complex.length / 2).round(), 0);
    for (int i = 0; i < complex.length / 2; i++) {
      // take only the +ive half of the fft result
      amplitude[i] = complex[i].abs() / voltageLength;
      if (amplitude[i] > max) {
        // search for the tallest peak, the fundamental
        max = amplitude[i];
        index = i;
      }
    }
    double noiseThreshold = 0.1;
    if (max >= noiseThreshold) {
      return frequency[index];
    } else {
      return -1;
    }
  }

  double findFrequency(List<double> voltage, double samplingInterval) {
    int voltageLength = voltage.length;
    List<double> frequency;
    List<double> amplitude;
    int index = 0;
    double max = 0;
    List<Complex> complex;

    double voltageMean = voltage.arithmeticMean();
    for (int i = 0; i < voltageLength; i++) {
      voltage[i] = voltage[i] - voltageMean;
    }
    frequency = fftFrequency(voltageLength, samplingInterval)
        .sublist(0, (voltageLength / 2).round());
    complex = fft(voltage.map((x) => Complex(x)).toList());
    amplitude = List<double>.filled((complex.length / 2).round(), 0);
    for (int i = 0; i < complex.length / 2; i++) {
      // take only the +ive half of the fft result
      amplitude[i] = complex[i].abs() / voltageLength;
      if (amplitude[i] > max) {
        // search for the tallest peak, the fundamental
        max = amplitude[i];
        index = i;
      }
    }
    return frequency[index];
  }

  List<double> rfftFrequency(int n, double space) {
    List<double> returnArray = List<double>.filled(n + 1, 0);
    for (int i = 0; i < n + 1; i++) {
      returnArray[i] = (i / 2).floor() / (n * space);
    }
    return returnArray.sublist(1, returnArray.length);
  }

  List<double> fftFrequency(int n, double space) {
    double value = 1.0 / (n * space);
    int N = ((n - 1) / 2).floor() + 1;
    List<double> results = List<double>.filled(n, 0);
    for (int i = 0; i < N; i++) {
      results[i] = i.toDouble();
      results[i] = results[i] * value;
    }
    int j = N;
    for (int i = -(((n - 1) / 2).floor()); i < 0; i++) {
      results[j] = i.toDouble();
      results[j] = results[j] * value;
      j++;
    }
    return results;
  }

  List<double> fftToRfft(List<Complex> complex) {
    List<double> real = List<double>.filled(complex.length, 0);
    List<double> imaginary = List<double>.filled(complex.length, 0);
    List<double> result = List<double>.filled(complex.length, 0);
    int j = 0;
    int k = 0;
    int l = 0;
    for (int i = 0; i < complex.length / 2 + 1; i++) {
      real[i] = complex[i].real.toDouble();
      imaginary[i] = complex[i].imaginary.toDouble();
    }

    for (int i = 0; i < complex.length / 2 + 1; i++) {
      if (real[j] == 0.0 && imaginary[k] == 0) {
        result[l++] = 0.0;
        j++;
        k++;
      } else if (real[j] != 0 && imaginary[k] == 0) {
        result[l++] = real[j++];
        k++;
      } else {
        result[l++] = real[j++];
        result[l++] = imaginary[k++];
      }
    }
    return result;
  }
}
