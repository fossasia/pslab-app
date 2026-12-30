import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/others/oscilloscope_spot_parser.dart';

List<List<double>> _xy(List<FlSpot> spots) =>
    spots.map((s) => [s.x, s.y]).toList();

void main() {
  final recorded = [
    [const FlSpot(0, 1.5), const FlSpot(2, -1.25), const FlSpot(4, 3e-7)],
    [const FlSpot(0, -0.5), const FlSpot(2, 0.25)],
  ];
  final expected = [
    [
      [0.0, 1.5],
      [2.0, -1.25],
      [4.0, 3e-7],
    ],
    [
      [0.0, -0.5],
      [2.0, 0.25],
    ],
  ];

  test('reads a frame saved to CSV or TXT', () {
    // The csv codec writes the recorded waveforms with toString().
    final parsed = parseOscilloscopeSpotLists(recorded.toString());
    expect(parsed.map(_xy).toList(), expected);
  });

  test('reads spots written as (x, y)', () {
    final parsed = parseOscilloscopeSpotLists(
      '[[(0.0, 1.5), (2.0, -1.25), (4.0, 3e-7)], [(0.0, -0.5), (2.0, 0.25)]]',
    );
    expect(parsed.map(_xy).toList(), expected);
  });

  test('reads spots written as FlSpot(x, y)', () {
    final parsed = parseOscilloscopeSpots(
      '[FlSpot(0.0, -0.5), FlSpot(2.0, 0.25)]',
    );
    expect(_xy(parsed), expected[1]);
  });

  test('reads points stored as [x, y] lists', () {
    final parsed = parseOscilloscopeSpotLists([
      [
        [0, 1.5],
        [2, -1.25],
        [4, 3e-7],
      ],
      [
        [0, -0.5],
        [2, 0.25],
      ],
    ]);
    expect(parsed.map(_xy).toList(), expected);
  });

  test('reads a map of channels', () {
    final parsed = parseOscilloscopeSpotLists({
      'CH1': recorded[0],
      'CH2': recorded[1],
    });
    expect(parsed.map(_xy).toList(), expected);
  });
}
