import 'dart:math';

import 'package:data/data.dart';
import 'package:pslab/others/logger_service.dart';

class AnalyticsClass {
  //---------------------------- Sine Fit ---------------------------------//
  List<double> sineFit(List<double> xReal, List<double> yReal) {
    int n = xReal.length;
    int index = 0;
    List<double> frequencyArray = [];
    List<double> yReal2 = List<double>.filled(yReal.length, 0);
    List<double> yHat = [];
    List<double> yHatSquare = [];
    double maximum = 0;
    double returnOffset = 0;
    double frequency;
    double returnFrequency;
    double amplitude;
    double returnAmplitude;
    double phase;
    double returnPhase;
    List<double> initialValues;
    List<Complex> complex;

    double offset = (yReal.reduce(max) + yReal.reduce(min)) / 2;
    for (int i = 0; i < yReal.length; i++) {
      yReal2[i] = yReal[i] - offset;
    }

    complex = fft(yReal2.map((x) => Complex(x)).toList());
    yHat = fftToRfft(complex);
    yHatSquare = List<double>.filled(yHat.length, 0);
    for (int i = 0; i < yHat.length; i++) {
      yHatSquare[i] = pow(yHat[i], 2).toDouble();
      if (yHatSquare[i] > maximum) {
        maximum = yHatSquare[i];
        index = i;
      }
    }

    frequencyArray = rfftFrequency(n, (xReal[1] - xReal[0]) / (2 * pi));
    frequency = frequencyArray[index];
    frequency /= (2 * pi);

    amplitude = (yReal.reduce(max) - yReal.reduce(min)) / 2;

    phase = 0;

    initialValues = [amplitude, frequency, phase, 0];

    LevenbergMarquardt optimizer = LevenbergMarquardt(
      ParametrizedUnaryFunction.list(
        DataType.float,
        4,
        (List<double> params) {
          double a1 = params[0];
          double a2 = params[1];
          double a3 = params[2];
          double a4 = params[3];
          return (x) => (a4 + a1 * sin((a2 * (2 * pi)).abs() * x + a3));
        },
      ),
      initialValues: initialValues,
    );

    LevenbergMarquardtResult result = optimizer.fit(
      xs: Vector.fromList(DataType.float, xReal),
      ys: Vector.fromList(DataType.float, yReal2),
    );

    amplitude = result.parameters[0];
    frequency = result.parameters[1];
    phase = result.parameters[2];
    returnOffset = result.parameters[3];

    if (frequency < 0) {
      logger.w("sineFit: Negative frequency");
    }

    returnOffset += offset;
    returnPhase = ((phase) * 180 / (3.14));
    if (amplitude < 0) {
      returnPhase -= 180;
    }
    if (returnPhase < 0) {
      returnPhase = (returnPhase + 720) % 360;
    }
    returnFrequency = 1e6 * frequency.abs();
    returnAmplitude = amplitude.abs();
    return [returnAmplitude, returnFrequency, returnOffset, returnPhase];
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
    // The first and last samples have one neighbour. Take its value only if
    // they are outside the range of the others, as an edge can be next to them.
    if (y.length > 2) {
      List<double> inner = y.sublist(1, y.length - 1);
      double top = inner.reduce(max);
      double bottom = inner.reduce(min);
      if (y.first > top || y.first < bottom) y.first = y[1];
      if (y.last > top || y.last < bottom) y.last = y[y.length - 2];
    }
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
