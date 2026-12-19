import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/communication/digitalChannel/digital_channel.dart';

void main() {
  for (final mode in [
    DigitalChannel.everyRisingEdge,
    DigitalChannel.everyFourthRisingEdge,
  ]) {
    test('mode $mode preserves all rising transitions', () {
      final channel = DigitalChannel(0)..mode = mode;
      channel.loadData(LinkedHashMap.of({'LA1': 0}), [0, 64, 128, 192]);

      channel.generateAxes();

      expect(channel.getXAxis(), [0, 1, 1, 1, 2, 2, 2, 3, 3, 3]);
      expect(channel.getYAxis(), [0, 0, 1, 0, 0, 1, 0, 0, 1, 0]);
    });
  }
}
