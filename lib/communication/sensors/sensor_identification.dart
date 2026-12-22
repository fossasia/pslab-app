import 'package:pslab/communication/peripherals/i2c.dart';
import 'package:pslab/others/logger_service.dart';

class DetectedSensors {
  final List<String> names;
  final Map<String, String> addresses;

  DetectedSensors(this.names, this.addresses);
}

Future<DetectedSensors> scanSensors(I2C i2c) async {
  final scannedAddresses = await i2c.scan(null);

  // list of sensors with only a single distinct ID
  const knownSensors = <int, List<String>>{
    13: ['HMC5883L'], // QMC5883L
    30: ['HMC5883L'], // Original HMC5883L
    44: ['HMC5883L'], // QMC5883P
    64: ['SHT21'],
    72: ['ADS1115'],
    87: ['MAX30102'],
    119: ['BMP180'],
  };

  final detectedSensors = <String>[];
  final sensorAddresses = <String, String>{};

  void addSensor(String name, int address) {
    detectedSensors.add(name);
    sensorAddresses[name] = '0x${address.toRadixString(16).toUpperCase()}';
  }

  for (final address in scannedAddresses) {
    if (address == 104 || address == 105) {
      try {
        final deviceId = await i2c.readByte(address, 0x75);
        if (deviceId == 104) {
          addSensor('MPU6050', address);
        } else if (deviceId == 112 || deviceId == 113 || deviceId == 115) {
          addSensor('MPU925X', address);
        } else {
          logger.w('Unknown MPU device ID $deviceId at address $address');
        }
      } catch (e) {
        logger.e('Failed to read MPU ID at address $address: $e');
      }
    } else if (address == 0x29 || address == 0x49) {
      final sensor = await identifyLightOrDistanceSensor(address, i2c.readByte);
      if (sensor != null) {
        addSensor(sensor, address);
      } else {
        logger.w('Unknown sensor at address 0x${address.toRadixString(16)}');
      }
    } else if (address == 57) {
      var foundSpecific = false;
      try {
        final apdsId = await i2c.readByte(57, 0x92);
        if (apdsId == 171) {
          addSensor('APDS9960', address);
          foundSpecific = true;
        }
      } catch (e) {
        logger.e('Failed to read APDS9960 ID at address 57: $e');
      }

      if (!foundSpecific) {
        try {
          final tslId = await i2c.readByte(57, 0x8A);
          if (isTsl2561Id(tslId)) {
            addSensor('TSL2561', address);
            foundSpecific = true;
          }
        } catch (e) {
          logger.e('Failed to read TSL2561 ID at address 57: $e');
        }
      }

      if (!foundSpecific) {
        addSensor('TSL2561', address);
        addSensor('APDS9960', address);
      }
    } else if (address == 90) {
      var foundSpecific = false;
      try {
        final ccsId = await i2c.readByte(90, 0x20);
        if (ccsId == 129) {
          addSensor('CCS811', address);
          foundSpecific = true;
        }
      } catch (e) {
        logger.e('Failed to read CCS811 ID at address 90: $e');
      }

      if (!foundSpecific) {
        addSensor('MLX90614', address);
        addSensor('CCS811', address);
      }
    } else if (knownSensors.containsKey(address)) {
      for (final sensorName in knownSensors[address]!) {
        addSensor(sensorName, address);
      }
    } else {
      logger.i(
          "Detected unknown sensor with address 0x${address.toRadixString(16).toUpperCase()} ($address)");
    }
  }

  return DetectedSensors(detectedSensors, sensorAddresses);
}

bool isTsl2561Id(int id) {
  final partNumber = id & 0xF0;
  return partNumber == 0x10 || partNumber == 0x50;
}

Future<String?> identifyLightOrDistanceSensor(
  int address,
  Future<int> Function(int address, int register) readByte,
) async {
  try {
    if (isTsl2561Id(await readByte(address, 0x8A))) {
      return 'TSL2561';
    }
  } catch (e) {
    logger.w('Failed to read TSL2561 ID at address $address: $e');
  }

  if (address == 0x29) {
    try {
      if (await readByte(address, 0xC0) == 0xEE) {
        return 'VL53L0X';
      }
    } catch (e) {
      logger.w('Failed to read VL53L0X ID at address $address: $e');
    }
  }

  return null;
}
