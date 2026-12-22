import 'package:pslab/communication/peripherals/i2c.dart';

class BH1750 {
  static final String tag = "BH1750";

  static final int powerOn = 0x01;
  static final int reset = 0x07;
  static final int res1000mLx = 0x10;
  static final int res500mLx = 0x11;
  static final int res4000mLx = 0x13;

  final I2C i2c;

  static final List<int> gainChoices = [res500mLx, res1000mLx, res4000mLx];
  static final List<String> gainLiteralChoices = [
    "500mLx",
    "1000mLx",
    "4000mLx"
  ];
  int gain = 0;
  int mode = res500mLx;
  static final List<double> scaling = [2, 1, 0.25];

  static const int numPlots = 1;
  static const List<String> plotNames = ["Lux"];
  final int address = 0x23;
  final String name = "Luminosity";

  BH1750(this.i2c) {
    init();
  }

  void init() {
    mode = res500mLx;
    i2c.writeBulk(address, [mode]);
  }

  void setRange(String g) {
    int gainIndex = gainLiteralChoices.indexOf(g);
    if (gainIndex >= 0) {
      mode = gainChoices[gainIndex];
      i2c.writeBulk(address, [mode]);
    }
  }

  // H-resolution mode 2 counts in steps of 0.5 lx, so its counts are halved.
  static double luxFromCounts(int counts, int mode) {
    double lux = counts / 1.2;
    return mode == res500mLx ? lux / 2 : lux;
  }

  Future<List<int>> getVals(int numBytes) async {
    return await i2c.simpleRead(address, numBytes);
  }

  Future<double> getRaw() async {
    final int readMode = mode;
    List<int> vals = await getVals(2);
    if (vals.length == 2 && vals[0] >= 0 && vals[1] >= 0) {
      return luxFromCounts((vals[0] << 8) | vals[1], readMode);
    } else {
      return 0.0;
    }
  }
}
