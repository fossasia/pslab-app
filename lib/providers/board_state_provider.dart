import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/logger_service.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/settings_config_provider.dart';
import 'package:pslab/others/science_lab_common.dart';
import 'package:pslab/communication/handler/base.dart';
import 'package:pslab/communication/handler/wifi_comms_handler.dart';
import 'package:pslab/communication/handler/comms_handler.dart';
import 'package:pslab/hal/hardware_board.dart';
import 'package:pslab/hal/labrador_board.dart';
import 'package:pslab/hal/pslab_board.dart';
import 'package:pslab/communication/labrador/labrador_platform_manager.dart';

import 'package:pslab/src/rust/api/common.dart' as rust_api;

class BoardStateProvider extends ChangeNotifier {
  late SettingsConfigProvider configProvider;
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();

  bool initialisationStatus = false;
  bool pslabIsConnected = false;
  bool hasPermission = false;
  late ScienceLabCommon scienceLabCommon;

  String pslabVersionID = 'Not Connected';
  String pslabVersionIDV6 = 'PSLab V6';
  String pslabVersionIDV5 = 'PSLab V5';
  String pslabVersionIDMini = 'PSLab Pico';
  String pslabVersionIDLabrador = 'EspoTek Labrador';

  int pslabVersion = 0;
  int pslabFirmwareVersion = 0;
  bool _isProcessing = false;
  
  // Track in-progress initialization to allow awaiting by concurrent callers
  Future<void>? _initFuture;

  HardwareBoard? activeBoard;

  String wifiHost = '192.168.4.1';

  final ValueNotifier<String?> legacyFirmwareNotifier = ValueNotifier(null);

  static const EventChannel _androidUsbEventChannel =
      EventChannel('io.pslab/usb_events');
  Timer? _desktopHotplugTimer;

  BoardStateProvider() {
    scienceLabCommon = getIt.get<ScienceLabCommon>();
    configProvider = SettingsConfigProvider();
  }

  void setWifiHost(String host) {
    wifiHost = host;
    notifyListeners();
  }

  bool get isLabrador =>
      activeBoard is LabradorHardwareBoard ||
      pslabVersionID == pslabVersionIDLabrador;

  String? get lastError => LabradorPlatformManager.instance.lastError;

  Future<bool> connectLabradorWeb() async {
    if (!kIsWeb) return false;
    if (_isProcessing) return false;
    _isProcessing = true;

    try {
      final success = await LabradorPlatformManager.instance.connectWeb();
      if (success) {
        pslabVersionID = pslabVersionIDLabrador;
        pslabVersion = 8;
        pslabFirmwareVersion = 1;
        pslabIsConnected = true;

        activeBoard = LabradorHardwareBoard(
          version: pslabVersionIDLabrador,
          vid: 0x03EB,
          pid: 0xBA94,
        );

        ScienceLabCommon.communicationHandler.openedBoard = const Board(
          version: 'EspoTek Labrador',
          vid: 0x03EB,
          pid: 0xBA94,
        );
        ScienceLabCommon.communicationHandler.connected = true;

        notifyListeners();
        return true;
      }
    } catch (e) {
      logger.e("Failed to connect Labrador on Web: $e");
    } finally {
      _isProcessing = false;
    }
    return false;
  }

  Future<void> disconnect() async {
    _resetConnectionState();
  }

  Future<void> initialize() async {
    // If initialization is already running, return the shared Future
    if (_isProcessing && _initFuture != null) {
      return _initFuture;
    }
    
    if (_isProcessing) return;
    _isProcessing = true;

    // Create a new initialization Future
    final completer = Completer<void>();
    _initFuture = completer.future;

    try {
      if (!scienceLabCommon.isConnected() && activeBoard == null) {
        await scienceLabCommon.initialize();

        if (!kIsWeb &&
            (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
          bool success = await _connectToDesktopDynamic();
          if (!success) {
            logger.w("Device not found on any available USB/COM port.");
          }
        } else {
          bool portOpened = await scienceLabCommon.openDevice();
          if (portOpened) {
            await _validateHandshake();
          }
        }
      }

      if (configProvider.config.autoStart && !kIsWeb) {
        if (defaultTargetPlatform == TargetPlatform.android) {
          _androidUsbEventChannel
              .receiveBroadcastStream()
              .listen(_handleUsbEvent);
        } else if (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux) {
          _startDesktopMonitor();
        }
      }

      Connectivity()
          .onConnectivityChanged
          .listen((List<ConnectivityResult> results) {
        if (results.contains(ConnectivityResult.none)) {
          scienceLabCommon.setWiFiConnected(false);
          _resetConnectionState();
        }
      });
      
      completer.complete();
    } catch (e) {
      // Clear the failed Future so initialization can be retried
      _initFuture = null;
      completer.completeError(e);
      rethrow;
    } finally {
      // Always reset processing flag to allow retries
      _isProcessing = false;
    }
  }

  Future<bool> _connectToDesktopDynamic() async {
    if (ScienceLabCommon.communicationHandler is! UsbCommunicationHandler) {
      return false;
    }

    final comms =
        ScienceLabCommon.communicationHandler as UsbCommunicationHandler;

    List<String> ports = rust_api.getAvailablePorts();

    for (String port in ports) {
      try {
        logger.d("Testing port $port for connection handshake...");
        comms.targetPortName = port;
        if (port == "USB_LABRADOR") {
          rust_api.initLabradorDesktop();
          logger.i("Found EspoTek Labrador on USB!");
          pslabVersionID = pslabVersionIDLabrador;
          pslabVersion = 8;
          pslabIsConnected = true;

          activeBoard = LabradorHardwareBoard(
            version: pslabVersionIDLabrador,
            vid: 0x03EB,
            pid: 0xBA94,
          );

          comms.openedBoard = const Board(
            version: 'EspoTek Labrador',
            vid: 0x03EB,
            pid: 0xBA94,
          );
          comms.connected = true;

          notifyListeners();
          return true;
        }
        bool portOpened = await scienceLabCommon.openDevice();

        if (portOpened) {
          await setPSLabVersionIDs();

          if (pslabVersionID == pslabVersionIDV6 ||
              pslabVersionID == pslabVersionIDV5 ||
              pslabVersionID == pslabVersionIDMini) {
            logger.i("Found PSLab on $port!");
            pslabIsConnected = true;

            activeBoard = PSLabHardwareBoard(
              version: pslabVersionID,
              vid: 0x10C4,
              pid: 0xEA60,
            );

            await fetchFirmwareVersion();

            notifyListeners();
            return true;
          } else {
            logger.w(
                "Device on $port failed handshake. Closing and moving to next port...");
            comms.close();
            _resetConnectionState();
          }
        }
      } catch (e) {
        logger.w("Exception while testing $port: $e");
        comms.close();
        _resetConnectionState();
      }
    }

    comms.targetPortName = null;
    return false;
  }

  void _startDesktopMonitor() {
    bool wasConnected = false;
    _desktopHotplugTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      bool isConnected = rust_api.checkDesktopDevicePresent();

      if (isConnected && !wasConnected) {
        _handleUsbEvent("ATTACHED");
      } else if (!isConnected && wasConnected) {
        _handleUsbEvent("DETACHED");
      }
      wasConnected = isConnected;
    });
  }

  Future<void> _handleUsbEvent(dynamic event) async {
    final String eventStr = event.toString();

    final bool isAttached = eventStr == "ATTACHED" ||
        eventStr == "android.hardware.usb.action.USB_DEVICE_ATTACHED";
    final bool isDetached = eventStr == "DETACHED" ||
        eventStr == "android.hardware.usb.action.USB_DEVICE_DETACHED";

    if (isAttached) {
      if (_isProcessing) return;
      _isProcessing = true;

      try {
        if (!scienceLabCommon.isConnected() && await attemptToConnectPSLab()) {
          if (!kIsWeb &&
              (Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
            await _connectToDesktopDynamic();
          } else {
            bool portOpened = await scienceLabCommon.openDevice();
            if (portOpened) {
              await _validateHandshake();
            }
          }
        }
      } catch (e) {
        logger.e("Error auto-connecting on USB Attach: $e");
      } finally {
        _isProcessing = false;
        notifyListeners();
      }
    } else if (isDetached && !scienceLabCommon.isWiFiConnected()) {
      _resetConnectionState();
    }
  }

  Future<void> initializeWiFi() async {
    if (!pslabIsConnected) {
      if (ScienceLabCommon.communicationHandler is! WifiCommsHandler) {
        ScienceLabCommon.communicationHandler = WifiCommsHandler(
          host: wifiHost,
        );
        scienceLabCommon.getScienceLab().mCommunicationHandler =
            ScienceLabCommon.communicationHandler;
      }
      bool portOpened = await scienceLabCommon.openWiFiDevice();
      if (portOpened) {
        await _validateHandshake();
      }
    }
  }

  Future<void> _validateHandshake() async {
    final openedBoard = ScienceLabCommon.communicationHandler.openedBoard;
    if (openedBoard?.version == 'EspoTek Labrador') {
      logger.i("Found EspoTek Labrador on Android via USB OTG!");
      pslabVersionID = pslabVersionIDLabrador;
      pslabVersion = 8;
      pslabIsConnected = true;

      activeBoard = LabradorHardwareBoard(
        version: pslabVersionIDLabrador,
        vid: 0x03EB,
        pid: 0xBA94,
      );

      pslabFirmwareVersion = 1;
      notifyListeners();
      return;
    }

    await setPSLabVersionIDs();

    if (pslabVersion == 0 || pslabVersionID == 'Not Connected') {
      logger.w(
          "Port opened, but device failed the Version Handshake. Rejecting generic device.");
      _resetConnectionState();
    } else {
      logger.i("Handshake successful: $pslabVersionID");
      pslabIsConnected = true;

      if (pslabVersionID == pslabVersionIDLabrador) {
        activeBoard = LabradorHardwareBoard(
          version: pslabVersionIDLabrador,
          vid: 0x03EB,
          pid: 0xBA94,
        );
      } else {
        activeBoard = PSLabHardwareBoard(
          version: pslabVersionID,
          vid: 0x10C4,
          pid: 0xEA60,
        );
      }

      await fetchFirmwareVersion();
    }
    notifyListeners();
  }

  void _resetConnectionState() {
    activeBoard?.disconnect();
    activeBoard = null;
    ScienceLabCommon.communicationHandler.openedBoard = null;
    scienceLabCommon.setConnected(false);
    pslabIsConnected = false;
    pslabVersionID = 'Not Connected';
    pslabVersion = 0;
    pslabFirmwareVersion = 0;
    notifyListeners();
  }

  Future<void> setPSLabVersionIDs() async {
    String rawVersion = await getIt.get<ScienceLab>().getVersion();
    rawVersion = rawVersion.trim();
    if (rawVersion == pslabVersionIDLabrador ||
        rawVersion.contains('EspoTek Labrador')) {
      pslabVersionID = pslabVersionIDLabrador;
      pslabVersion = 8;
    } else if (rawVersion.contains(pslabVersionIDMini)) {
      pslabVersionID = pslabVersionIDMini;
      pslabVersion = 7;
    } else if (rawVersion.contains(pslabVersionIDV6)) {
      pslabVersionID = pslabVersionIDV6;
      pslabVersion = 6;
    } else if (rawVersion.contains(pslabVersionIDV5)) {
      pslabVersionID = pslabVersionIDV5;
      pslabVersion = 5;
    } else {
      pslabVersionID = 'Not Connected';
      pslabVersion = 0;
    }
  }

  Future<void> fetchFirmwareVersion() async {
    if (pslabVersionID == pslabVersionIDLabrador) {
      pslabFirmwareVersion = 1;
      return;
    }
    if (getIt.get<ScienceLab>().isConnected()) {
      pslabFirmwareVersion =
          await getIt.get<ScienceLab>().mPacketHandler.getFirmwareVersion();
    }
    if (pslabFirmwareVersion < 3 && pslabFirmwareVersion != 0) {
      legacyFirmwareNotifier.value = "LegacyFirmwareDetected";
    }
  }

  Future<bool> attemptToConnectPSLab() async {
    if (scienceLabCommon.isConnected()) {
      logger.d("Device Connected Successfully");
      return true;
    } else {
      await scienceLabCommon.initialize();
      if (scienceLabCommon.isDeviceFound()) {
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _desktopHotplugTimer?.cancel();
    super.dispose();
  }
}
