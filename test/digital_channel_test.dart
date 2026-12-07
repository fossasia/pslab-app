import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/digitalChannel/digital_channel.dart';

void main() {
  const risingEdgeModes = {
    'every rising edge': DigitalChannel.everyRisingEdge,
    'every fourth rising edge': DigitalChannel.everyFourthRisingEdge,
    'every sixteenth rising edge': DigitalChannel.everySixteenthRisingEdge,
  };

  for (final mode in risingEdgeModes.entries) {
    test('plots the waveform in ${mode.key} mode', () {
      final channel = DigitalChannel(0)..mode = mode.value;
      channel.loadData(LinkedHashMap.of({'LA1': 0}), [64, 128, 192]);

      channel.generateAxes();

      expect(channel.getXAxis(), [0, 2, 2, 2, 3, 3, 3]);
      expect(channel.getYAxis(), [0, 0, 1, 0, 0, 1, 0]);
    });
  }
}
