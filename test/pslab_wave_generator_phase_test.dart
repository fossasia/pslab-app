import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/hal/pslab_wave_generator.dart';

class _RecordingLab extends Fake implements ScienceLab {
  List<double>? args;

  @override
  Future<double> sqrPWM(
    double frequency,
    double h0,
    double p1,
    double h1,
    double p2,
    double h2,
    double p3,
    double h3,
    bool pulse,
  ) async {
    args = [frequency, h0, p1, h1, p2, h2, p3, h3];
    return frequency;
  }
}

void main() {
  test('SQR2-SQR4 phases in degrees reach sqrPWM as a fraction of a period',
      () async {
    final lab = _RecordingLab();

    await PSLabWaveGenerator(lab).generateDigitalPwms(
      freq: 1000,
      duty1: 0.5,
      phase2: 90,
      duty2: 0.4,
      phase3: 180,
      duty3: 0.3,
      phase4: 270,
      duty4: 0.2,
    );

    expect(lab.args, [1000, 0.5, 0.25, 0.4, 0.5, 0.3, 0.75, 0.2]);
  });

  test('zero phase stays zero', () async {
    final lab = _RecordingLab();

    await PSLabWaveGenerator(lab).generateDigitalPwms(
      freq: 500,
      duty1: 0.5,
      phase2: 0,
      duty2: 0.5,
      phase3: 0,
      duty3: 0.5,
      phase4: 0,
      duty4: 0.5,
    );

    expect(lab.args, [500, 0.5, 0, 0.5, 0, 0.5, 0, 0.5]);
  });
}
