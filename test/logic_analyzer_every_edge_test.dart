import 'dart:collection';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/digitalChannel/digital_channel.dart';
import 'package:pslab/providers/logic_analyzer_state_provider.dart';

List<(double, double)> chart(List<double> rawTimestamps, double offset) {
  final channel = DigitalChannel(0)..mode = DigitalChannel.everyEdge;
  channel.loadData(LinkedHashMap.of({'LA1': 1}), rawTimestamps);
  channel.generateAxes();
  final spots = LogicAnalyzerStateProvider.everyEdgeSpots(
      channel.getXAxis(), channel.getYAxis(), offset);
  return [for (final FlSpot spot in spots) (spot.x, spot.y)];
}

void main() {
  test('draws the only edge of a capture', () {
    // Timestamps are in 1/64 us, so the edge is at 10 us.
    expect(chart([0, 640], 0), [(0.0, 0.0), (10.0, 0.0), (10.0, 1.0)]);
  });

  test('draws the last edge of a capture on its channel', () {
    expect(chart([0, 640, 1280, 1920], 2), [
      (0.0, 2.0),
      (10.0, 2.0),
      (10.0, 3.0),
      (20.0, 3.0),
      (20.0, 2.0),
      (30.0, 2.0),
      (30.0, 3.0),
    ]);
  });

  test('keeps sampled levels as they were', () {
    final spots = LogicAnalyzerStateProvider.everyEdgeSpots(
        [0, 1, 2, 3], [0, 0, 1, 1], 0);
    expect([for (final spot in spots) (spot.x, spot.y)],
        [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (2.0, 1.0), (3.0, 1.0)]);
  });
}
