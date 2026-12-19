import 'dart:async';
import 'dart:collection';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:pslab/communication/digitalChannel/digital_channel.dart';
import 'package:pslab/communication/science_lab.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/logger_service.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/logic_analyzer_config_provider.dart';
import 'package:pslab/theme/colors.dart';
import 'package:pslab/providers/board_state_provider.dart';
import 'package:pslab/hal/hardware_board.dart';
import 'package:pslab/hal/labrador_board.dart';
import 'package:pslab/hal/logic_analyzer_interface.dart';

class LogicAnalyzerStateProvider extends ChangeNotifier {
  LogicAnalyzerConfigProvider? _configProvider;
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();
  static const singleChannelAxisMin = -0.1;
  static const singleChannelAxisMax = 1.1;
  static const double twoChannelAxisMin = -0.3;
  static const double twoChannelAxisMax = 3.3;
  static const double threeChannelAxisMin = -0.5;
  static const double threeChannelAxisMax = 5.5;
  static const double fourChannelAxisMin = -0.7;
  static const double fourChannelAxisMax = 7.7;
  static const int everyEdge = 1;
  static const int disabled = 0;
  static const int everyFourthRisingEdge = 4;
  static const int everyRisingEdge = 3;
  static const int everyFallingEdge = 2;

  late int channelMode;
  late int currentChannel;
  late List<String> channels;
  late List<String> analysisChannelNames;
  late List<String> analysisEdgesNames;
  late Map<String, int> channelMap;
  late List<FlSpot> tempInput;
  late DigitalChannel digitalChannel;
  late List<DigitalChannel> digitalChannels;
  late List<List<FlSpot>> dataSets;

  late String channelSelectSpinner1;
  late String channelSelectSpinner2;
  late String channelSelectSpinner3;
  late String channelSelectSpinner4;
  late String edgeSelectSpinner1;
  late String edgeSelectSpinner2;
  late String edgeSelectSpinner3;
  late String edgeSelectSpinner4;

  late double maxY;
  late double minY;

  late ScienceLab _scienceLab;
  late bool isProcessing;
  late bool isData;

  bool isPlayingBack = false;

  double recordingDurationUs = 0;

  DateTime? recordedAt;

  double playbackPositionUs = 0;
  bool isPlaybackPaused = false;
  Timer? _playbackTimer;
  static const Duration _playbackTick = Duration(milliseconds: 50);
  static const Duration _playbackSweep = Duration(seconds: 5);

  void startPlaybackAnimation() {
    if (recordingDurationUs <= 0) return;
    playbackPositionUs = 0;
    isPlaybackPaused = false;
    _runPlaybackTimer();
    notifyListeners();
  }

  void _runPlaybackTimer() {
    _playbackTimer?.cancel();
    final double stepUs = recordingDurationUs *
        (_playbackTick.inMilliseconds / _playbackSweep.inMilliseconds);
    _playbackTimer = Timer.periodic(_playbackTick, (timer) {
      if (isPlaybackPaused) return;
      playbackPositionUs += stepUs;
      if (playbackPositionUs >= recordingDurationUs) {
        playbackPositionUs = recordingDurationUs;
        isPlaybackPaused = true;
        timer.cancel();
      }
      notifyListeners();
    });
  }

  void togglePlaybackPause() {
    if (!isPlayingBack) return;
    if (playbackPositionUs >= recordingDurationUs) {
      playbackPositionUs = 0;
      isPlaybackPaused = false;
      _runPlaybackTimer();
    } else {
      isPlaybackPaused = !isPlaybackPaused;
    }
    notifyListeners();
  }

  void seekPlayback(double positionUs) {
    if (!isPlayingBack) return;
    playbackPositionUs = positionUs.clamp(0.0, recordingDurationUs);
    notifyListeners();
  }

  @override
  void dispose() {
    _playbackTimer?.cancel();
    super.dispose();
  }

  List<List<dynamic>> _recordedData = [];

  Position? currentPosition;

  late List<String> channelNames;
  LogicAnalyzerStateProvider() {
    channelNames = [
      appLocalizations.channelLA1,
      appLocalizations.channelLA2,
      appLocalizations.channelLA3,
      appLocalizations.channelLA4,
    ];
    channelMode = 1;
    channels = channelNames;
    channelMap = {};
    channelMap[channelNames[0]] = 0;
    channelMap[channelNames[1]] = 1;
    channelMap[channelNames[2]] = 2;
    channelMap[channelNames[3]] = 3;
    analysisChannelNames = [];
    analysisEdgesNames = [];
    tempInput = [];
    digitalChannels = [];
    dataSets = [];

    channelSelectSpinner1 = channelNames[0];
    channelSelectSpinner2 = channelNames[1];
    channelSelectSpinner3 = channelNames[2];
    channelSelectSpinner4 = channelNames[3];
    edgeSelectSpinner1 = appLocalizations.analysisOptionEveryEdge.toUpperCase();
    edgeSelectSpinner2 = appLocalizations.analysisOptionEveryEdge.toUpperCase();
    edgeSelectSpinner3 = appLocalizations.analysisOptionEveryEdge.toUpperCase();
    edgeSelectSpinner4 = appLocalizations.analysisOptionEveryEdge.toUpperCase();

    maxY = singleChannelAxisMax;
    minY = singleChannelAxisMin;

    _scienceLab = getIt<ScienceLab>();
    isProcessing = false;
    isData = false;
    updateAvailableChannels();
  }

  void updateAvailableChannels() {
    final board = getIt.get<BoardStateProvider>().activeBoard;
    if (board is LabradorHardwareBoard) {
      channelNames = [
        appLocalizations.channelLA1,
        appLocalizations.channelLA2,
      ];
      channels = channelNames;
      if (channelMode > 2) {
        channelMode = 2;
      }
    } else {
      channelNames = [
        appLocalizations.channelLA1,
        appLocalizations.channelLA2,
        appLocalizations.channelLA3,
        appLocalizations.channelLA4,
      ];
      channels = channelNames;
    }
    notifyListeners();
  }

  void setConfigProvider(
      LogicAnalyzerConfigProvider logicAnalyzerConfigProvider) {
    _configProvider = logicAnalyzerConfigProvider;
  }

  Future<void> _getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      logger.w('Location services are disabled.');
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        logger.w('Location permissions are denied');
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      logger.w(
          'Location permissions are permanently denied, we cannot request permissions.');
      return;
    }

    final LocationSettings locationSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
    );

    currentPosition =
        await Geolocator.getCurrentPosition(locationSettings: locationSettings);
  }

  Future<bool> analyze() async {
    final boardProvider = getIt.get<BoardStateProvider>();
    final HardwareBoard? board = boardProvider.activeBoard;
    final LogicAnalyzerInterface? logicAnalyzer = board?.logicAnalyzer;
    final bool isLabrador = board is LabradorHardwareBoard;

    final bool isBoardConnected =
        (board?.isConnected ?? false) || _scienceLab.isConnected();

    if (!isBoardConnected) {
      return false;
    }
    isProcessing = true;
    notifyListeners();

    try {
      currentChannel = 0;
      dataSets.clear();
      analysisChannelNames.clear();
      analysisEdgesNames.clear();
      digitalChannels.clear();

      final int effectiveMode =
          isLabrador ? channelMode.clamp(1, 2) : channelMode;

      switch (effectiveMode) {
        case 1:
          analysisChannelNames.add(channelSelectSpinner1);
          analysisEdgesNames.add(edgeSelectSpinner1);
          break;
        case 2:
          analysisChannelNames
              .addAll([channelSelectSpinner1, channelSelectSpinner2]);
          analysisEdgesNames.addAll([edgeSelectSpinner1, edgeSelectSpinner2]);
          break;
        case 3:
          analysisChannelNames.addAll([
            channelSelectSpinner1,
            channelSelectSpinner2,
            channelSelectSpinner3
          ]);
          analysisEdgesNames.addAll(
              [edgeSelectSpinner1, edgeSelectSpinner2, edgeSelectSpinner3]);
          break;
        case 4:
          analysisChannelNames.addAll([
            channelSelectSpinner1,
            channelSelectSpinner2,
            channelSelectSpinner3,
            channelSelectSpinner4
          ]);
          analysisEdgesNames.addAll([
            edgeSelectSpinner1,
            edgeSelectSpinner2,
            edgeSelectSpinner3,
            edgeSelectSpinner4
          ]);
          break;
        default:
          analysisChannelNames.add(channelSelectSpinner1);
          analysisEdgesNames.add(edgeSelectSpinner1);
          break;
      }

      if (logicAnalyzer != null && isLabrador) {
        final Map<String, String> edgeOptions = {};
        for (int i = 0; i < analysisChannelNames.length; i++) {
          edgeOptions[analysisChannelNames[i]] = analysisEdgesNames[i];
        }

        final dataMap = await logicAnalyzer.capture(
          channels: analysisChannelNames,
          edgeOptions: edgeOptions,
        );

        for (int i = 0; i < analysisChannelNames.length; i++) {
          final chName = analysisChannelNames[i];
          final chData = dataMap[chName] ??
              LogicChannelData(
                timestampsUs: [0.0, 10000.0],
                logicLevels: [0.0, 0.0],
              );
          singleChannelEveryEdge(chData.timestampsUs, chData.logicLevels);
          currentChannel++;
        }

        if (effectiveMode == 1) {
          maxY = singleChannelAxisMax;
          minY = singleChannelAxisMin;
        } else {
          maxY = twoChannelAxisMax;
          minY = twoChannelAxisMin;
        }
      } else {
        switch (channelMode) {
          case 1:
            await captureOne(analysisChannelNames[0], analysisEdgesNames[0]);
            maxY = singleChannelAxisMax;
            minY = singleChannelAxisMin;
            break;
          case 2:
            await captureTwo(analysisChannelNames, analysisEdgesNames);
            maxY = twoChannelAxisMax;
            minY = twoChannelAxisMin;
            break;
          case 3:
            await captureThree(analysisChannelNames, analysisEdgesNames);
            maxY = threeChannelAxisMax;
            minY = threeChannelAxisMin;
            break;
          case 4:
            await captureFour(analysisChannelNames, analysisEdgesNames);
            maxY = fourChannelAxisMax;
            minY = fourChannelAxisMin;
            break;
          default:
            break;
        }
      }
      isData = true;
      return true;
    } finally {
      isProcessing = false;
      notifyListeners();
    }
  }

  double getMaxY() {
    return maxY;
  }

  double getMinY() {
    return minY;
  }

  void setDataSet() {
    dataSets.add(tempInput);
  }

  void singleChannelEveryEdge(List<double> xData, List<double> yData) {
    tempInput = [];
    List<double> temp = List.filled(xData.length, 0);
    List<double> yAxis = List.filled(yData.length, 0);

    for (int i = 0; i < xData.length; i++) {
      temp[i] = xData[i];
      yAxis[i] = yData[i];
    }

    List<double> xaxis = [];
    List<double> yaxis = [];
    xaxis.add(temp[0]);
    yaxis.add(yAxis[0]);

    for (int i = 1; i < xData.length; i++) {
      if (temp[i] != temp[i - 1]) {
        xaxis.add(temp[i]);
        yaxis.add(yAxis[i]);
      }
    }

    if (yaxis.length > 1) {
      if (yaxis[1] == yaxis[0]) {
        tempInput.add(FlSpot(xaxis[0], (yaxis[0] + 2 * currentChannel)));
      } else {
        tempInput.add(FlSpot(xaxis[0], (yaxis[0] + 2 * currentChannel)));
        tempInput.add(FlSpot(xaxis[0], (yaxis[1] + 2 * currentChannel)));
      }
      for (int i = 1; i < xaxis.length - 1; i++) {
        if (yaxis[i] == yaxis[i + 1]) {
          tempInput.add(FlSpot(xaxis[i], (yaxis[i] + 2 * currentChannel)));
        } else {
          tempInput.add(FlSpot(xaxis[i], (yaxis[i] + 2 * currentChannel)));
          tempInput.add(FlSpot(xaxis[i], (yaxis[i + 1] + 2 * currentChannel)));
        }
      }
      tempInput.add(FlSpot(xaxis[xaxis.length - 1],
          (yaxis[xaxis.length - 1] + 2 * currentChannel)));
    } else {
      tempInput.add(FlSpot(xaxis[0], (yaxis[0] + 2 * currentChannel)));
    }

    setDataSet();
  }

  void singleChannelFourthRisingEdge(List<double> xData) {
    tempInput = [];
    double xaxis = xData[0];
    tempInput
        .add(FlSpot(xaxis.toDouble(), (0 + 2 * currentChannel).toDouble()));
    tempInput
        .add(FlSpot(xaxis.toDouble(), (1 + 2 * currentChannel).toDouble()));
    tempInput
        .add(FlSpot(xaxis.toDouble(), (0 + 2 * currentChannel).toDouble()));
    double check = xaxis;
    int count = 0;

    if (xData.length > 1) {
      for (int i = 1; i < xData.length; i++) {
        xaxis = xData[i];
        if (xaxis != check) {
          if (count == 3) {
            tempInput.add(
                FlSpot(xaxis.toDouble(), (0 + 2 * currentChannel).toDouble()));
            tempInput.add(
                FlSpot(xaxis.toDouble(), (1 + 2 * currentChannel).toDouble()));
            tempInput.add(
                FlSpot(xaxis.toDouble(), (0 + 2 * currentChannel).toDouble()));
            count = 0;
          } else {
            count++;
          }
          check = xaxis;
        }
      }
    }

    setDataSet();
  }

  void singleChannelRisingEdges(List<double> xData, List<double> yData) {
    tempInput = [];

    if (xData.isNotEmpty && yData.isNotEmpty) {
      tempInput.add(FlSpot(
          xData[0].toDouble(), (yData[0] + 2 * currentChannel).toDouble()));
    }

    for (int i = 1; i + 2 < xData.length && i + 2 < yData.length; i += 3) {
      tempInput.add(FlSpot(
          xData[i].toDouble(), (yData[i] + 2 * currentChannel).toDouble()));
      tempInput.add(FlSpot(xData[i + 1].toDouble(),
          (yData[i + 1] + 2 * currentChannel).toDouble()));
      tempInput.add(FlSpot(xData[i + 2].toDouble(),
          (yData[i + 2] + 2 * currentChannel).toDouble()));
    }

    setDataSet();
  }

  void singleChannelFallingEdges(List<double> xData, List<double> yData) {
    tempInput = [];

    if (xData.isNotEmpty && yData.isNotEmpty) {
      tempInput.add(FlSpot(
          xData[0].toDouble(), (yData[0] + 2 * currentChannel).toDouble()));
    }

    for (int i = 1; i + 2 < xData.length && i + 2 < yData.length; i += 3) {
      tempInput.add(FlSpot(
          xData[i].toDouble(), (yData[i] + 2 * currentChannel).toDouble()));
      tempInput.add(FlSpot(xData[i + 1].toDouble(),
          (yData[i + 1] + 2 * currentChannel).toDouble()));
      tempInput.add(FlSpot(xData[i + 2].toDouble(),
          (yData[i + 2] + 2 * currentChannel).toDouble()));
    }

    setDataSet();
  }

  void singleChannelOtherEdges(List<double> xData, List<double> yData) {
    tempInput = [];

    for (int i = 0; i < xData.length; i++) {
      double xaxis = xData[i];
      double yaxis = yData[i];
      tempInput.add(
          FlSpot(xaxis.toDouble(), (yaxis + 2 * currentChannel).toDouble()));
    }

    setDataSet();
  }

  Future<void> captureOne(String channelName, String edgeName) async {
    String edgeOption = "";
    bool holder;

    try {
      channels[0] = channelName;

      int channelNumber = _scienceLab.calculateDigitalChannel(channelName)!;
      digitalChannel = _scienceLab.getDigitalChannel(channelNumber);
      edgeOption = edgeName;

      switch (edgeOption) {
        case "EVERY EDGE":
          digitalChannel.mode = everyEdge;
          break;
        case "EVERY FALLING EDGE":
          digitalChannel.mode = everyFallingEdge;
          break;
        case "EVERY RISING EDGE":
          digitalChannel.mode = everyRisingEdge;
          break;
        case "EVERY FOURTH RISING EDGE":
          digitalChannel.mode = everyFourthRisingEdge;
          break;
        case "DISABLED":
          digitalChannel.mode = disabled;
          break;
        default:
          digitalChannel.mode = everyEdge;
          break;
      }

      List<int> modes = [everyEdge, everyEdge];
      if (channelNumber < modes.length) {
        modes[channelNumber] = digitalChannel.mode;
      }
      await _scienceLab.startTwoChannelLA(
          ['LA1', 'LA2'], modes, 67, null, null, null);
      await Future.delayed(const Duration(seconds: 1));
      LinkedHashMap<String, int>? data = await _scienceLab.getLAInitialStates();
      await Future.delayed(const Duration(seconds: 1));
      holder = await _scienceLab.fetchLAChannel(channelNumber, data!, 1);
    } catch (e) {
      logger.e("Error in captureOne: $e");
      holder = false;
    }

    if (holder) {
      List<double> xAxis = digitalChannel.getXAxis();
      List<double> yAxis = digitalChannel.getYAxis();

      String string1 = "";
      String string2 = "";
      for (int i = 0; i < xAxis.length; i++) {
        string1 += "${xAxis[i].toStringAsFixed(2)},";
        string2 += "${yAxis[i].toStringAsFixed(2)},";
      }
      logger.t("X-Axis: $string1");
      logger.t("Y-Axis: $string2");

      switch (edgeOption) {
        case "EVERY EDGE":
          singleChannelEveryEdge(xAxis, yAxis);
          break;
        case "EVERY FALLING EDGE":
          singleChannelFallingEdges(xAxis, yAxis);
          break;
        case "EVERY RISING EDGE":
          singleChannelRisingEdges(xAxis, yAxis);
          break;
        case "EVERY FOURTH RISING EDGE":
          singleChannelRisingEdges(xAxis, yAxis);
          break;
        default:
          singleChannelOtherEdges(xAxis, yAxis);
          break;
      }
    }
  }

  Future<void> captureTwo(
      List<String> channelNames, List<String> edgeNames) async {
    List<String> edgeOption = List.filled(channelMode, "");
    bool holder1, holder2;

    try {
      channels[0] = channelNames[0];
      channels[1] = channelNames[1];

      int channelNumber1 =
          _scienceLab.calculateDigitalChannel(channelNames[0])!;
      int channelNumber2 =
          _scienceLab.calculateDigitalChannel(channelNames[1])!;

      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber1));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber2));
      edgeOption[0] = edgeNames[0];
      edgeOption[1] = edgeNames[1];

      List<int> modes = [];
      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
          case "EVERY FALLING EDGE":
            digitalChannels[i].mode = everyFallingEdge;
            modes.add(everyFallingEdge);
            break;
          case "EVERY RISING EDGE":
            digitalChannels[i].mode = everyRisingEdge;
            modes.add(everyRisingEdge);
            break;
          case "EVERY FOURTH RISING EDGE":
            digitalChannels[i].mode = everyFourthRisingEdge;
            modes.add(everyFourthRisingEdge);
            break;
          case "DISABLED":
            digitalChannels[i].mode = disabled;
            modes.add(disabled);
            break;
          default:
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
        }
      }

      await _scienceLab.startTwoChannelLA(
          channelNames, modes, 67, null, null, null);
      await Future.delayed(const Duration(seconds: 1));
      LinkedHashMap<String, int>? data = await _scienceLab.getLAInitialStates();
      await Future.delayed(const Duration(seconds: 1));
      holder1 = await _scienceLab.fetchLAChannel(channelNumber1, data!, 2);
      await Future.delayed(const Duration(seconds: 1));
      holder2 = await _scienceLab.fetchLAChannel(channelNumber2, data, 2);
    } catch (e) {
      logger.e("Error in captureTwo: $e");
      holder1 = false;
      holder2 = false;
    }

    if (holder1 && holder2) {
      List<List<double>> xaxis = [];
      xaxis.add(digitalChannels[0].getXAxis());
      xaxis.add(digitalChannels[1].getXAxis());

      List<List<double>> yaxis = [];
      yaxis.add(digitalChannels[0].getYAxis());
      yaxis.add(digitalChannels[1].getYAxis());

      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            singleChannelEveryEdge(xaxis[i], yaxis[i]);
            break;
          case "EVERY FALLING EDGE":
            singleChannelFallingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY FOURTH RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          default:
            singleChannelOtherEdges(xaxis[i], yaxis[i]);
            break;
        }
        currentChannel++;
      }
    }
  }

  Future<void> captureThree(
      List<String> channelNames, List<String> edgeNames) async {
    List<String> edgeOption = List.filled(channelMode, "");
    bool holder1, holder2, holder3;

    try {
      channels[0] = channelNames[0];
      channels[1] = channelNames[1];
      channels[2] = channelNames[2];

      int channelNumber1 =
          _scienceLab.calculateDigitalChannel(channelNames[0])!;
      int channelNumber2 =
          _scienceLab.calculateDigitalChannel(channelNames[1])!;
      int channelNumber3 =
          _scienceLab.calculateDigitalChannel(channelNames[2])!;

      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber1));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber2));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber3));
      edgeOption[0] = edgeNames[0];
      edgeOption[1] = edgeNames[1];
      edgeOption[2] = edgeNames[2];

      List<int> modes = [];
      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
          case "EVERY FALLING EDGE":
            digitalChannels[i].mode = everyFallingEdge;
            modes.add(everyFallingEdge);
            break;
          case "EVERY RISING EDGE":
            digitalChannels[i].mode = everyRisingEdge;
            modes.add(everyRisingEdge);
            break;
          case "EVERY FOURTH RISING EDGE":
            digitalChannels[i].mode = everyFourthRisingEdge;
            modes.add(everyFourthRisingEdge);
            break;
          case "DISABLED":
            digitalChannels[i].mode = disabled;
            modes.add(disabled);
            break;
          default:
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
        }
      }
      modes.add(everyEdge);
      List<bool> triggerChannel = [];
      triggerChannel.add(true);
      triggerChannel.add(true);
      triggerChannel.add(true);
      await _scienceLab.startFourChannelLA(
          null, null, modes, null, triggerChannel);
      await Future.delayed(const Duration(seconds: 1));
      LinkedHashMap<String, int>? data = await _scienceLab.getLAInitialStates();
      await Future.delayed(const Duration(seconds: 1));
      holder1 = await _scienceLab.fetchLAChannel(channelNumber1, data!, 3);
      await Future.delayed(const Duration(seconds: 1));
      holder2 = await _scienceLab.fetchLAChannel(channelNumber2, data, 3);
      await Future.delayed(const Duration(seconds: 1));
      holder3 = await _scienceLab.fetchLAChannel(channelNumber3, data, 3);
    } catch (e) {
      holder1 = false;
      holder2 = false;
      holder3 = false;
      logger.e("Error in captureThree: $e");
    }

    if (holder1 && holder2 && holder3) {
      List<List<double>> xaxis = [];
      xaxis.add(digitalChannels[0].getXAxis());
      xaxis.add(digitalChannels[1].getXAxis());
      xaxis.add(digitalChannels[2].getXAxis());

      List<List<double>> yaxis = [];
      yaxis.add(digitalChannels[0].getYAxis());
      yaxis.add(digitalChannels[1].getYAxis());
      yaxis.add(digitalChannels[2].getYAxis());

      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            singleChannelEveryEdge(xaxis[i], yaxis[i]);
            break;
          case "EVERY FALLING EDGE":
            singleChannelFallingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY FOURTH RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          default:
            singleChannelOtherEdges(xaxis[i], yaxis[i]);
            break;
        }
        currentChannel++;
      }
    }
  }

  Future<void> captureFour(
      List<String> channelNames, List<String> edgeNames) async {
    List<String> edgeOption = List.filled(channelMode, "");
    bool holder1, holder2, holder3, holder4;

    try {
      channels[0] = channelNames[0];
      channels[1] = channelNames[1];
      channels[2] = channelNames[2];
      channels[3] = channelNames[3];

      int channelNumber1 =
          _scienceLab.calculateDigitalChannel(channelNames[0])!;
      int channelNumber2 =
          _scienceLab.calculateDigitalChannel(channelNames[1])!;
      int channelNumber3 =
          _scienceLab.calculateDigitalChannel(channelNames[2])!;
      int channelNumber4 =
          _scienceLab.calculateDigitalChannel(channelNames[3])!;

      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber1));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber2));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber3));
      digitalChannels.add(_scienceLab.getDigitalChannel(channelNumber4));
      edgeOption[0] = edgeNames[0];
      edgeOption[1] = edgeNames[1];
      edgeOption[2] = edgeNames[2];
      edgeOption[3] = edgeNames[3];

      List<int> modes = [];
      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
          case "EVERY FALLING EDGE":
            digitalChannels[i].mode = everyFallingEdge;
            modes.add(everyFallingEdge);
            break;
          case "EVERY RISING EDGE":
            digitalChannels[i].mode = everyRisingEdge;
            modes.add(everyRisingEdge);
            break;
          case "EVERY FOURTH RISING EDGE":
            digitalChannels[i].mode = everyFourthRisingEdge;
            modes.add(everyFourthRisingEdge);
            break;
          case "DISABLED":
            digitalChannels[i].mode = disabled;
            modes.add(disabled);
            break;
          default:
            digitalChannels[i].mode = everyEdge;
            modes.add(everyEdge);
            break;
        }
      }
      List<bool> triggerChannel = [];
      triggerChannel.add(true);
      triggerChannel.add(true);
      triggerChannel.add(true);

      await _scienceLab.startFourChannelLA(
          null, null, modes, null, triggerChannel);
      await Future.delayed(const Duration(seconds: 1));
      LinkedHashMap<String, int>? data = await _scienceLab.getLAInitialStates();
      await Future.delayed(const Duration(seconds: 1));
      holder1 = await _scienceLab.fetchLAChannel(channelNumber1, data!, 4);
      await Future.delayed(const Duration(seconds: 1));
      holder2 = await _scienceLab.fetchLAChannel(channelNumber2, data, 4);
      await Future.delayed(const Duration(seconds: 1));
      holder3 = await _scienceLab.fetchLAChannel(channelNumber3, data, 4);
      await Future.delayed(const Duration(seconds: 1));
      holder4 = await _scienceLab.fetchLAChannel(channelNumber4, data, 4);
    } catch (e) {
      holder1 = false;
      holder2 = false;
      holder3 = false;
      holder4 = false;
      logger.e("Error in captureFour: $e");
    }

    if (holder1 && holder2 && holder3 && holder4) {
      List<List<double>> xaxis = [];
      xaxis.add(digitalChannels[0].getXAxis());
      xaxis.add(digitalChannels[1].getXAxis());
      xaxis.add(digitalChannels[2].getXAxis());
      xaxis.add(digitalChannels[3].getXAxis());

      List<List<double>> yaxis = [];
      yaxis.add(digitalChannels[0].getYAxis());
      yaxis.add(digitalChannels[1].getYAxis());
      yaxis.add(digitalChannels[2].getYAxis());
      yaxis.add(digitalChannels[3].getYAxis());

      for (int i = 0; i < channelMode; i++) {
        switch (edgeOption[i]) {
          case "EVERY EDGE":
            singleChannelEveryEdge(xaxis[i], yaxis[i]);
            break;
          case "EVERY FALLING EDGE":
            singleChannelFallingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          case "EVERY FOURTH RISING EDGE":
            singleChannelRisingEdges(xaxis[i], yaxis[i]);
            break;
          default:
            singleChannelOtherEdges(xaxis[i], yaxis[i]);
            break;
        }
        currentChannel++;
      }
    }
  }

  List<List<FlSpot>> parseFlSpotList(String data) {
    String clean = data.trim();
    if (clean.startsWith('[[') && clean.endsWith(']]')) {
      clean = clean.substring(2, clean.length - 2);
    }

    List<String> groups = clean.split('], [');

    return groups.map((group) {
      List<String> tuples = group.split('), (');
      return tuples.map((tuple) {
        String cleaned = tuple.replaceAll('(', '').replaceAll(')', '');
        List<String> parts = cleaned.split(',');
        if (parts.length <= 2) {
          return FlSpot(0.0, 0.0);
        }
        double x = double.tryParse(parts[0].trim()) ?? 0.0;
        double y = double.tryParse(parts[1].trim()) ?? 0.0;

        return FlSpot(x, y);
      }).toList();
    }).toList();
  }

  List<String> parseList(String input) {
    String clean = input.trim();
    if (clean.startsWith('[') && clean.endsWith(']')) {
      clean = clean.substring(1, clean.length - 1);
    }

    return clean.split(',').map((s) => s.trim()).toList();
  }

  void loadPlaybackData(List<List<dynamic>> playbackData) {
    final row = playbackData[playbackData.length - 1];
    dataSets = parseFlSpotList(row[2].toString());
    maxY = double.parse(row[3].toString());
    minY = double.parse(row[4].toString());
    analysisChannelNames = parseList(row[5].toString());
    analysisEdgesNames = parseList(row[6].toString());
    channelMode = analysisChannelNames.length;

    recordedAt = DateTime.tryParse(row[1].toString());
    if (recordedAt == null) {
      final epoch = int.tryParse(row[0].toString());
      if (epoch != null) {
        recordedAt = DateTime.fromMillisecondsSinceEpoch(epoch);
      }
    }
    double maxX = 0;
    for (final set in dataSets) {
      for (final spot in set) {
        if (spot.x > maxX) maxX = spot.x;
      }
    }
    recordingDurationUs = maxX;

    setConfigData();
    isData = true;
    isPlayingBack = true;
    startPlaybackAnimation();
  }

  void setConfigData() {
    switch (channelMode) {
      case 1:
        channelSelectSpinner1 = analysisChannelNames[0];
        edgeSelectSpinner1 = analysisEdgesNames[0];
        break;
      case 2:
        channelSelectSpinner1 = analysisChannelNames[0];
        channelSelectSpinner2 = analysisChannelNames[1];
        edgeSelectSpinner1 = analysisEdgesNames[0];
        edgeSelectSpinner2 = analysisEdgesNames[1];
        break;
      case 3:
        channelSelectSpinner1 = analysisChannelNames[0];
        channelSelectSpinner2 = analysisChannelNames[1];
        channelSelectSpinner3 = analysisChannelNames[2];
        edgeSelectSpinner1 = analysisEdgesNames[0];
        edgeSelectSpinner2 = analysisEdgesNames[1];
        edgeSelectSpinner3 = analysisEdgesNames[2];
        break;
      case 4:
        channelSelectSpinner1 = analysisChannelNames[0];
        channelSelectSpinner2 = analysisChannelNames[1];
        channelSelectSpinner3 = analysisChannelNames[2];
        channelSelectSpinner4 = analysisChannelNames[3];
        edgeSelectSpinner1 = analysisEdgesNames[0];
        edgeSelectSpinner2 = analysisEdgesNames[1];
        edgeSelectSpinner3 = analysisEdgesNames[2];
        edgeSelectSpinner4 = analysisEdgesNames[3];
        break;
      default:
        break;
    }
  }

  Future<bool> logData() async {
    if (!_scienceLab.isConnected()) {
      return false;
    }
    if (_configProvider!.config.includeLocationData) {
      await _getCurrentLocation();
    }
    _recordedData = [
      [
        'Timestamp',
        'DateTime',
        'Readings',
        'maxY',
        'minY',
        'Channels',
        'Edges',
        'Latitude',
        'Longitude'
      ]
    ];
    final now = DateTime.now();
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss.SSS');
    _recordedData.add(
      [
        now.millisecondsSinceEpoch.toString(),
        dateFormat.format(now),
        dataSets,
        maxY,
        minY,
        analysisChannelNames,
        analysisEdgesNames,
        _configProvider!.config.includeLocationData
            ? currentPosition?.latitude.toString() ?? 0
            : 0,
        _configProvider!.config.includeLocationData
            ? currentPosition?.longitude.toString() ?? 0
            : 0
      ],
    );
    return true;
  }

  List<List<dynamic>> get recordedData => _recordedData;

  List<LineChartBarData> createPlots() {
    List<LineChartBarData> plots = [];
    plots.addAll(
      List<LineChartBarData>.generate(
        dataSets.length,
        (index) {
          return LineChartBarData(
            spots: dataSets[index],
            color: logicAnalyzerChannelColors[
                index % logicAnalyzerChannelColors.length],
            barWidth: 2,
            dotData: const FlDotData(
              show: false,
            ),
          );
        },
      ),
    );
    return plots;
  }
}
