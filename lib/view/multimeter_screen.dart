import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:pslab/constants.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/providers/locator.dart';
import 'package:pslab/providers/multimeter_config_provider.dart';
import 'package:pslab/providers/multimeter_state_provider.dart';
import 'package:pslab/theme/colors.dart';
import 'package:pslab/view/logged_data_screen.dart';
import 'package:pslab/view/multimeter_config_screen.dart';
import 'package:pslab/view/widgets/common_scaffold_widget.dart';
import 'package:pslab/view/widgets/export_helper.dart';
import 'package:pslab/view/widgets/guide_widget.dart';
import 'package:pslab/view/widgets/multimeter_knob.dart';

class MultimeterScreen extends StatefulWidget {
  final String icRecord = 'assets/icons/ic_record_white.png';
  final multimeterCircuit =
      'assets/images/guide_images/capacitance_resistor_multimeter_guide.png';
  final List<List<dynamic>>? playbackData;
  const MultimeterScreen({super.key, this.playbackData});

  @override
  State<StatefulWidget> createState() => _MultimeterScreenState();
}

class _MultimeterScreenState extends State<MultimeterScreen> {
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();
  late MultimeterStateProvider _provider;
  late MultimeterConfigProvider? _configProvider;
  bool _showGuide = false;
  Future<void>? _recordingStartFuture;
  double _scrollAccumulator = 0.0;
  static const double _scrollThreshold = 50.0;

  void _handleInstrumentScroll(
    PointerSignalEvent event,
    MultimeterStateProvider provider,
  ) {
    if (event is! PointerScrollEvent) return;
    _scrollAccumulator += event.scrollDelta.dy;
    if (_scrollAccumulator.abs() < _scrollThreshold) return;
    final direction = _scrollAccumulator < 0 ? 1 : -1;
    _scrollAccumulator = 0.0;
    provider.stepMode(direction);
  }

  void _hideInstrumentGuide() {
    setState(() {
      _showGuide = false;
    });
  }

  @override
  void initState() {
    _provider = MultimeterStateProvider();
    _configProvider = MultimeterConfigProvider();
    _provider.setConfigProvider(_configProvider!);

    _provider.onPlaybackEnd = () {
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    };

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.playbackData != null) {
        _provider.startPlayback(widget.playbackData!);
      } else {
        _provider.logData();
      }
    });
    super.initState();
  }

  List<Widget> _getMultimeterContent() {
    return [
      InstrumentIntroText(text: appLocalizations.multimeterIntro),
      InstrumentImage(imagePath: widget.multimeterCircuit),
      InstrumentIntroText(
        text: appLocalizations.resistanceCapacitanceCaption,
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      InstrumentBulletPoint(
        text: appLocalizations.resistanceCapacitanceBulletPoint1,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.resistanceCapacitanceBulletPoint2,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.resistanceCapacitanceBulletPoint3,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.resistanceCapacitanceBulletPoint4,
      ),
      InstrumentIntroText(
        text: appLocalizations.voltageMeasurementCaption,
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      InstrumentBulletPoint(
        text: appLocalizations.voltageMeasurementBulletPoint1,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.voltageMeasurementBulletPoint2,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.voltageMeasurementBulletPoint3,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.voltageMeasurementBulletPoint4,
      ),
      InstrumentIntroText(
        text: appLocalizations.frequencyPulseCaption,
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      InstrumentBulletPoint(
        text: appLocalizations.frequencyPulseBulletPoint1,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.frequencyPulseBulletPoint2,
      ),
      InstrumentBulletPoint(
        text: appLocalizations.frequencyPulseBulletPoint3,
      ),
      const InstrumentCompatibilitySection(
        pslabRequired: true,
      ),
    ];
  }

  void _showOptionsMenu() {
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width,
        0,
        0,
        MediaQuery.of(context).size.height,
      ),
      items: [
        PopupMenuItem(
          value: 'show_logged_data',
          child: Text(appLocalizations.showLoggedData),
        ),
        PopupMenuItem(
          value: 'multimeter_config',
          child: Text(appLocalizations.multimeterConfigs),
        ),
      ],
      elevation: 8,
    ).then((value) {
      if (value != null) {
        switch (value) {
          case 'show_logged_data':
            _navigateToLoggedData();
            break;
          case 'multimeter_config':
            _navigateToConfig();
            break;
        }
      }
    });
  }

  void _navigateToConfig() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            ChangeNotifierProvider<MultimeterConfigProvider>.value(
          value: _configProvider!,
          child: const MultimeterConfigScreen(),
        ),
      ),
    );
  }

  Future<void> _navigateToLoggedData() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LoggedDataScreen(
          instrumentNames: [appLocalizations.multimeter.toLowerCase()],
          appBarName: appLocalizations.multimeter,
          instrumentIcons: [instrumentIcons[1]],
        ),
      ),
    );
  }

  void _showInstrumentGuide() {
    setState(() {
      _showGuide = true;
    });
  }

  Future<void> _toggleRecording() async {
    if (_provider.isRecording) {
      await _saveRecording();
    } else {
      final startFuture = _provider.startRecording();
      _recordingStartFuture = startFuture;

      late bool hasStarted;
      try {
        hasStarted = await startFuture;
      } finally {
        if (identical(_recordingStartFuture, startFuture)) {
          _recordingStartFuture = null;
        }
      }
      if (!mounted) return;
      if (hasStarted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${appLocalizations.recordingStarted}...',
              style: TextStyle(color: snackBarContentColor),
            ),
            backgroundColor: snackBarBackgroundColor,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              appLocalizations.notConnected,
              style: TextStyle(color: snackBarContentColor),
            ),
            backgroundColor: snackBarBackgroundColor,
          ),
        );
      }
    }
  }

  Future<void> _saveRecording() async {
    final data = _provider.stopRecording();
    await ExportHelper.handleSaveData(
      context: context,
      instrumentName: appLocalizations.multimeter.toLowerCase(),
      data: data,
    );
  }

  Future<void> _handleBackPressed() async {
    final startFuture = _recordingStartFuture;
    if (startFuture != null) {
      try {
        await startFuture;
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    if (_provider.isRecording) {
      await _saveRecording();
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => _provider,
        ),
      ],
      child: Consumer<MultimeterStateProvider>(
        builder: (context, provider, _) {
          return Stack(
            children: [
              CommonScaffold(
                title: provider.isPlayingBack
                    ? '${appLocalizations.multimeterTitle} - ${appLocalizations.playback}'
                    : appLocalizations.multimeterTitle,
                key: const Key(multimeterScreenTitleKey),
                onOptionsPressed:
                    provider.isPlayingBack ? null : _showOptionsMenu,
                onGuidePressed: _showInstrumentGuide,
                onRecordPressed:
                    provider.isPlayingBack ? null : _toggleRecording,
                onBackPressed: _handleBackPressed,
                isRecording: provider.isRecording,
                isPlayingBack: provider.isPlayingBack,
                isPlaybackPaused: provider.isPlaybackPaused,
                onPlaybackPauseResume: provider.isPlayingBack
                    ? (provider.isPlaybackPaused
                        ? _provider.resumePlayback
                        : _provider.pausePlayback)
                    : null,
                onPlaybackStop: provider.isPlayingBack
                    ? () async {
                        await _provider.stopPlayback();
                      }
                    : null,
                body: SafeArea(
                  child: Listener(
                    onPointerSignal: (event) =>
                        _handleInstrumentScroll(event, provider),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return Column(
                          children: [
                            Expanded(
                              flex: 23,
                              child: Container(
                                margin: const EdgeInsets.all(10),
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      width: 1,
                                      color: multimeterBorderLightRed),
                                ),
                                child: Column(
                                  children: [
                                    Expanded(
                                      flex: 75,
                                      child: Container(
                                        padding: const EdgeInsets.only(
                                            right: 10, bottom: 10, left: 10),
                                        alignment: Alignment.centerRight,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            provider.value,
                                            style: TextStyle(
                                              fontSize: 50,
                                              fontStyle: FontStyle.italic,
                                              fontFamily: 'Digital-7',
                                              color: multimeterBorderBlack,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Divider(
                                      height: 1,
                                      color: multimeterDividerColor,
                                    ),
                                    Expanded(
                                      flex: 25,
                                      child: Container(
                                        alignment: Alignment.center,
                                        child: Text(
                                          provider.unit,
                                          style: TextStyle(
                                            fontSize: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 77,
                              child: Stack(
                                children: [
                                  Column(
                                    children: [
                                      Expanded(
                                        flex: 47,
                                        child: Container(
                                          width: double.infinity,
                                          margin: const EdgeInsets.symmetric(
                                              horizontal: 10),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10.0),
                                            border: Border.all(
                                                width: 3,
                                                color: multimeterBorderRed),
                                          ),
                                          child: Text(appLocalizations.voltage,
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  color: multimeterBorderRed,
                                                  fontWeight: FontWeight.bold),
                                              textAlign: TextAlign.center),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 53,
                                        child: Row(
                                          children: [
                                            Expanded(
                                              flex: constraints.maxWidth < 600
                                                  ? 67
                                                  : (constraints.maxWidth >
                                                          constraints.maxHeight
                                                      ? 56
                                                      : 63),
                                              child: Container(
                                                height: double.infinity,
                                                margin: const EdgeInsets.only(
                                                    top: 5,
                                                    left: 10,
                                                    right: 2,
                                                    bottom: 10),
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          10.0),
                                                  border: Border.all(
                                                      width: 3,
                                                      color: Colors.black),
                                                ),
                                                child: Align(
                                                  alignment:
                                                      Alignment.bottomCenter,
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.max,
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    children: [
                                                      Text(
                                                        appLocalizations.unitHz,
                                                        style: TextStyle(
                                                            fontSize: 15,
                                                            color:
                                                                multimeterBorderBlack,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold),
                                                        textAlign:
                                                            TextAlign.center,
                                                      ),
                                                      Transform.scale(
                                                        scale: 0.75,
                                                        child: Switch(
                                                          activeThumbColor:
                                                              multimeterBorderBlack,
                                                          value: provider
                                                              .isSwitchChecked,
                                                          onChanged:
                                                              (bool value) {
                                                            provider.setSwitch(
                                                                value);
                                                          },
                                                        ),
                                                      ),
                                                      Text(
                                                        appLocalizations
                                                            .countPulse,
                                                        style: TextStyle(
                                                            fontSize: 15,
                                                            color:
                                                                multimeterBorderBlack,
                                                            fontWeight:
                                                                FontWeight
                                                                    .bold),
                                                        textAlign:
                                                            TextAlign.center,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: constraints.maxWidth < 600
                                                  ? 33
                                                  : (constraints.maxWidth >
                                                          constraints.maxHeight
                                                      ? 44
                                                      : 37),
                                              child: Container(
                                                height: double.infinity,
                                                margin: const EdgeInsets.only(
                                                    top: 5,
                                                    left: 2,
                                                    right: 10,
                                                    bottom: 10),
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          10.0),
                                                  border: Border.all(
                                                      width: 3,
                                                      color:
                                                          multimeterBorderBlack),
                                                ),
                                                child: Align(
                                                  alignment:
                                                      Alignment.bottomCenter,
                                                  child: provider
                                                              .getSelectedIndex() ==
                                                          3
                                                      ? Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            Transform.scale(
                                                              scale: 0.75,
                                                              child: Switch(
                                                                activeThumbColor:
                                                                    multimeterBorderBlack,
                                                                value: provider
                                                                    .isContinuityChecked,
                                                                onChanged: (bool
                                                                    value) {
                                                                  provider
                                                                      .setContinuitySwitch(
                                                                          value);
                                                                },
                                                              ),
                                                            ),
                                                            Text(
                                                              "Cont.",
                                                              style: TextStyle(
                                                                  fontSize: 15,
                                                                  color:
                                                                      multimeterBorderBlack,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold),
                                                              textAlign:
                                                                  TextAlign
                                                                      .center,
                                                            ),
                                                          ],
                                                        )
                                                      : Text(
                                                          appLocalizations
                                                              .measure,
                                                          style: TextStyle(
                                                              fontSize: 15,
                                                              color:
                                                                  multimeterBorderBlack,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold),
                                                          textAlign:
                                                              TextAlign.center,
                                                        ),
                                                ),
                                              ),
                                            )
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: Align(
                                      alignment: Alignment.center,
                                      child: MultimeterKnob(),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (_showGuide)
                InstrumentOverviewDrawer(
                  instrumentName: appLocalizations.multimeter,
                  content: _getMultimeterContent(),
                  onHide: _hideInstrumentGuide,
                ),
            ],
          );
        },
      ),
    );
  }
}
