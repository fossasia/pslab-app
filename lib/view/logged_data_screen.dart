import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:pslab/theme/colors.dart';

import 'package:pslab/view/barometer_screen.dart';
import 'package:pslab/view/gyroscope_screen.dart';
import 'package:pslab/view/logic_analyzer_screen.dart';
import 'package:pslab/view/luxmeter_screen.dart';
import 'package:pslab/view/map_screen.dart';
import 'package:pslab/view/multimeter_screen.dart';
import 'package:pslab/view/oscilloscope_screen.dart';
import 'package:pslab/view/power_source_screen.dart';
import 'package:pslab/view/soundmeter_screen.dart';
import 'package:pslab/view/wave_generator_screen.dart';
import 'package:pslab/view/gas_sensor_screen.dart';
import 'package:pslab/view/thermometer_screen.dart';
import 'package:pslab/view/robotic_arm_screen.dart';
import 'package:pslab/view/accelerometer_screen.dart';
import 'package:pslab/view/compass_screen.dart';
import 'package:pslab/view/oled_display_screen.dart';

import '../l10n/app_localizations.dart';
import '../others/data_service.dart';
import '../others/recording_duration.dart';
import '../providers/locator.dart';
import 'logged_data_chart_screen.dart';

class LoggedDataScreen extends StatefulWidget {
  final List<String> instrumentNames;
  final String appBarName;
  final List<String> instrumentIcons;

  const LoggedDataScreen({
    super.key,
    required this.instrumentNames,
    required this.appBarName,
    required this.instrumentIcons,
  });

  @override
  State<LoggedDataScreen> createState() => _LoggedDataScreenState();
}

class LoggedDataFile {
  final String instrumentName;
  final FileSystemEntity file;
  final Duration? recordingDuration;

  LoggedDataFile({
    required this.instrumentName,
    required this.file,
    this.recordingDuration,
  });
}

class _LoggedDataScreenState extends State<LoggedDataScreen> {
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();
  final DataService _dataService = DataService();
  List<LoggedDataFile> _allFiles = [];
  List<LoggedDataFile> _filteredFiles = [];
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;

  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'LoggedDataKeys');
  int _selectedIndex = -1;
  final Map<String, GlobalKey> _itemKeys = {};
  bool _isSelectionMode = false;
  final Set<String> _selectedPaths = {};

  GlobalKey _keyFor(String path) =>
      _itemKeys.putIfAbsent(path, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  Future<void> _loadFiles() async {
    setState(() {
      _isLoading = true;
    });
    _allFiles = [];
    for (var name in widget.instrumentNames) {
      final files = await _dataService.getSavedFiles(name);
      for (var file in files) {
        final duration = await _dataService.computeRecordingDurationFromFile(
          File(file.path),
        );
        _allFiles.add(
          LoggedDataFile(
            instrumentName: name,
            file: file,
            recordingDuration: duration,
          ),
        );
      }
    }

    if (Platform.isAndroid) {
      try {
        final List<Map<String, String>> widgetListData = _allFiles.map((f) {
          final fileName = f.file.path.split('/').last;
          return {
            'fileName': fileName,
            'instrument': f.instrumentName,
          };
        }).toList();

        await HomeWidget.saveWidgetData<String>(
            'logs_json_key', jsonEncode(widgetListData));
        await HomeWidget.updateWidget(androidName: 'widget.WidgetReceiver');
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
        if (_selectedIndex >= _filteredFiles.length) {
          _selectedIndex = _filteredFiles.length - 1;
        }
      });
      _filterLogs(_searchController.text);
    }
  }

  void _ensureSelectedVisible() {
    if (_selectedIndex < 0 || _selectedIndex >= _filteredFiles.length) return;
    final ctx =
        _itemKeys[_filteredFiles[_selectedIndex].file.path]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 200),
        alignment: 0.5,
      );
    }
  }

  KeyEventResult _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_filteredFiles.isEmpty) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _selectedIndex =
          (_selectedIndex + 1).clamp(0, _filteredFiles.length - 1));
      _ensureSelectedVisible();
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(
          () => _selectedIndex = _selectedIndex <= 0 ? 0 : _selectedIndex - 1);
      _ensureSelectedVisible();
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_selectedIndex >= 0 && _selectedIndex < _filteredFiles.length) {
        final selected = _filteredFiles[_selectedIndex];
        _openFile(File(selected.file.path), selected.instrumentName);
      }
      return KeyEventResult.handled;
    } else if (event.logicalKey == LogicalKeyboardKey.delete) {
      if (_selectedIndex >= 0 && _selectedIndex < _filteredFiles.length) {
        _deleteFile(_filteredFiles[_selectedIndex].file.path);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _deleteFile(String filePath, {bool askConfirm = true}) async {
    bool confirmed = true;
    if (askConfirm) {
      confirmed = await showDialog<bool>(
            context: context,
            builder: (BuildContext context) {
              return AlertDialog(
                title: Text(appLocalizations.deleteFile),
                content: Text(appLocalizations.deleteHint),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(appLocalizations.cancel.toUpperCase()),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text(appLocalizations.delete),
                  ),
                ],
              );
            },
          ) ??
          false;
    }

    if (confirmed) {
      await _dataService.deleteFile(filePath);
      _loadFiles();
    }
  }

  Future<void> _renameFile(File file) async {
    final fullFileName = file.uri.pathSegments.last;
    final extensionIndex = fullFileName.lastIndexOf('.');

    final currentName = extensionIndex != -1
        ? fullFileName.substring(0, extensionIndex)
        : fullFileName;
    final extension =
        extensionIndex != -1 ? fullFileName.substring(extensionIndex) : '';

    final controller = TextEditingController(text: currentName);

    final newName = await showDialog<String>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(appLocalizations.renameLog),
          content: SizedBox(
            width: 250,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 16.0),
                  child: Text(
                    appLocalizations.renameHint,
                    style: TextStyle(fontSize: 14, color: hintTextColor),
                  ),
                ),
                SizedBox(
                  width: 250,
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    maxLines: 1,
                    decoration: InputDecoration(
                      border: const UnderlineInputBorder(),
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(color: primaryRed),
                      ),
                      suffixText: extension,
                    ),
                    onSubmitted: (value) => Navigator.of(context).pop(value),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                appLocalizations.cancel.toUpperCase(),
                style: TextStyle(color: primaryRed),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: Text(
                appLocalizations.ok,
                style: TextStyle(color: primaryRed),
              ),
            ),
          ],
        );
      },
    );

    if (newName == null ||
        newName.trim().isEmpty ||
        newName.trim() == currentName) {
      return;
    }

    final renameResult =
        await _dataService.renameFileWithResult(file.path, newName);
    if (!mounted) return;
    if (!renameResult.isSuccess) {
      final errorMessage =
          renameResult.failure == RenameFileFailure.alreadyExists
              ? appLocalizations.fileNameExists
              : appLocalizations.renameError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            errorMessage,
            style: TextStyle(color: snackBarContentColor),
          ),
          backgroundColor: snackBarBackgroundColor,
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          appLocalizations.renamed,
          style: TextStyle(color: snackBarContentColor),
        ),
        backgroundColor: snackBarBackgroundColor,
      ),
    );
    _loadFiles();
  }

  Future<void> _deleteAllFiles() async {
    if (_isLoading) return;
    if (_allFiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            appLocalizations.noLoggedData,
            style: TextStyle(color: snackBarContentColor),
          ),
          backgroundColor: snackBarBackgroundColor,
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(appLocalizations.deleteAllData),
          content: Text(appLocalizations.deleteCautionMessage),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(appLocalizations.cancel.toUpperCase()),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(appLocalizations.deleteAll),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      for (var name in widget.instrumentNames) {
        await _dataService.deleteAllFiles(name);
      }
      _loadFiles();
    }
  }

  Future<void> _openFile(File file, String instrumentName) async {
    if (instrumentName.toLowerCase() ==
        appLocalizations.logicAnalyzer.toLowerCase()) {
      return _playFile(file, instrumentName);
    }

    final data = await _dataService.readDataFromFile(file);
    if (mounted) {
      if (instrumentName.toLowerCase() == 'robotic arm') {
        Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => RoboticArmScreen(importedData: data)),
        );
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => LoggedDataChartScreen(
              fileName: file.path.split('/').last,
              instrumentName: instrumentName,
              data: data,
            ),
          ),
        );
      }
    }
  }

  Future<void> _playFile(File file, String instrumentName) async {
    final data = await _dataService.readDataFromFile(file);
    if (data.isNotEmpty && mounted) {
      switch (instrumentName.toLowerCase()) {
        case 'sound meter':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => SoundMeterScreen(playbackData: data)));
          break;
        case 'thermometer':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => ThermometerScreen(playbackData: data)));
          break;
        case 'barometer':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => BarometerScreen(playbackData: data)));
          break;
        case 'gyroscope':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => GyroscopeScreen(playbackData: data)));
          break;
        case 'power source':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => PowerSourceScreen(playbackData: data)));
          break;
        case 'luxmeter':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => LuxMeterScreen(playbackData: data)));
          break;
        case 'wave generator':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) =>
                      WaveGeneratorScreen(playbackData: data)));
          break;
        case 'oscilloscope':
          final recordingName = file.uri.pathSegments.last;
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => OscilloscopeScreen(
                      playbackData: data, playbackName: recordingName)));
          break;
        case 'multimeter':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => MultimeterScreen(playbackData: data)));
          break;
        case 'logic analyzer':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => LogicAnalyzerScreen(
                      playbackData: data,
                      fileName: file.uri.pathSegments.last)));
          break;
        case 'accelerometer':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) =>
                      AccelerometerScreen(playbackData: data)));
          break;
        case 'compass':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => CompassScreen(playbackData: data)));
          break;
        case 'oled display':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => OledDisplayScreen(importedData: data)));
          break;
        case 'gas sensor':
          Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => GasSensorScreen(playbackData: data)));
          break;
      }
    }
  }

  Future<void> _pickAndImportFile() async {
    final result = await _dataService.pickAndReadFile(widget.instrumentNames);

    if (result != null && mounted) {
      final data = result.$1;
      final instrumentName = result.$2;
      final originalFileName = result.$3;

      if (data.isEmpty) {
        String errorMsg = instrumentName.isEmpty
            ? 'Invalid file format. Could not detect a valid PSLab log.'
            : 'Invalid log format or unsupported instrument: $instrumentName';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(errorMsg, style: TextStyle(color: snackBarContentColor)),
            backgroundColor: snackBarBackgroundColor,
          ),
        );
        return;
      }

      String format = 'csv';
      if (originalFileName.toLowerCase().endsWith('.txt')) format = 'txt';
      if (originalFileName.toLowerCase().endsWith('.json')) format = 'json';

      String newName = originalFileName;
      int extIndex = newName.lastIndexOf('.');
      if (extIndex != -1) {
        newName = newName.substring(0, extIndex);
      }

      final file = await _dataService.saveDataFile(
          instrumentName, newName, data, format);

      await _loadFiles();
      if (!mounted) return;
      if (file == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              appLocalizations.failedToSave,
              style: TextStyle(color: snackBarContentColor),
            ),
            backgroundColor: snackBarBackgroundColor,
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Successfully imported into $instrumentName',
            style: TextStyle(color: snackBarContentColor),
          ),
          backgroundColor: snackBarBackgroundColor,
        ),
      );
    }
  }

  void _showOptionsMenu() {
    showMenu(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width,
        kToolbarHeight,
        0,
        0,
      ),
      items: [
        PopupMenuItem(
          value: 'select_logs',
          child: Text(appLocalizations.selectLogs),
        ),
        if (widget.instrumentNames.length == 1)
          PopupMenuItem(
            value: 'import_log',
            child: Text(appLocalizations.importLog),
          ),
        PopupMenuItem(
          value: 'delete_all',
          child: Text(appLocalizations.deleteAllData),
        ),
      ],
    ).then((value) {
      if (value != null) {
        switch (value) {
          case 'select_logs':
            _enterSelectionMode();
            break;
          case 'import_log':
            _pickAndImportFile();
            break;
          case 'delete_all':
            _deleteAllFiles();
            break;
        }
      }
    });
  }

  void _filterLogs(String query) {
    setState(() {
      if (query.trim().isEmpty) {
        _filteredFiles = List.from(_allFiles);
      } else {
        final search = query.trim().toLowerCase();
        _filteredFiles = _allFiles.where((loggedFile) {
          final fileName = loggedFile.file.uri.pathSegments.last.toLowerCase();
          final instrumentName = loggedFile.instrumentName.toLowerCase();
          return fileName.contains(search) || instrumentName.contains(search);
        }).toList();
      }
      _selectedPaths.removeWhere(
          (path) => !_filteredFiles.any((f) => f.file.path == path));
    });
  }

  void _enterSelectionMode({String? initialPath}) {
    setState(() {
      _isSelectionMode = true;
      _isSearching = false;
      _searchController.clear();
      _filteredFiles = List.from(_allFiles);
      _selectedPaths.clear();
      if (initialPath != null) {
        _selectedPaths.add(initialPath);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPaths.clear();
    });
  }

  void _togglePathSelection(String path) {
    setState(() {
      if (_selectedPaths.contains(path)) {
        _selectedPaths.remove(path);
      } else {
        _selectedPaths.add(path);
      }
    });
  }

  void _selectAllFiltered() {
    setState(() {
      _selectedPaths
        ..clear()
        ..addAll(_filteredFiles.map((f) => f.file.path));
    });
  }

  Future<void> _shareSelectedLogs() async {
    if (_selectedPaths.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            appLocalizations.noLogsSelectedToShare,
            style: TextStyle(color: snackBarContentColor),
          ),
          backgroundColor: snackBarBackgroundColor,
        ),
      );
      return;
    }
    await _dataService.shareFiles(_selectedPaths.toList());
    if (mounted) {
      _exitSelectionMode();
    }
  }

  @override
  Widget build(BuildContext context) {
    final playableInstruments = {
      appLocalizations.soundMeter.toLowerCase(),
      appLocalizations.barometer.toLowerCase(),
      appLocalizations.powerSource.toLowerCase(),
      appLocalizations.gyroscope.toLowerCase(),
      appLocalizations.luxMeter.toLowerCase(),
      appLocalizations.waveGenerator.toLowerCase(),
      appLocalizations.oscilloscope.toLowerCase(),
      appLocalizations.multimeter.toLowerCase(),
      appLocalizations.logicAnalyzer.toLowerCase(),
      appLocalizations.accelerometer.toLowerCase(),
      appLocalizations.compassTitle.toLowerCase(),
      appLocalizations.thermometerTitle.toLowerCase(),
      appLocalizations.oledDisplayTitle.toLowerCase(),
      appLocalizations.gasSensor.toLowerCase(),
    };

    return Scaffold(
      appBar: AppBar(
        backgroundColor: primaryRed,
        iconTheme: IconThemeData(color: appBarContentColor),
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                onChanged: _filterLogs,
                style: TextStyle(
                  color: appBarContentColor,
                ),
                decoration: InputDecoration(
                  hintText: appLocalizations.searchLoggedDataHint,
                  hintStyle: TextStyle(
                    color: searchBarHintTextColor,
                  ),
                  border: InputBorder.none,
                ),
                cursorColor: appBarContentColor,
              )
            : Text(
                _isSelectionMode
                    ? appLocalizations.logsSelectedCount(_selectedPaths.length)
                    : widget.appBarName,
                style: TextStyle(
                  color: appBarContentColor,
                  fontSize: 15,
                ),
              ),
        leading: _isSelectionMode
            ? IconButton(
                tooltip: appLocalizations.close,
                icon: const Icon(Icons.close),
                onPressed: _exitSelectionMode,
              )
            : null,
        actions: [
          if (_isSelectionMode) ...[
            IconButton(
              tooltip: appLocalizations.selectAllLogs,
              icon: const Icon(Icons.select_all),
              onPressed: _filteredFiles.isEmpty ? null : _selectAllFiltered,
            ),
            IconButton(
              tooltip: appLocalizations.shareSelectedLogs,
              icon: const Icon(Icons.share),
              onPressed: _shareSelectedLogs,
            ),
          ] else if (_isSearching)
            IconButton(
              tooltip: appLocalizations.close,
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() {
                  _isSearching = false;
                  _searchController.clear();
                  _filteredFiles = List.from(_allFiles);
                });
              },
            )
          else ...[
            IconButton(
              tooltip: appLocalizations.search,
              icon: const Icon(Icons.search),
              onPressed: () {
                setState(() {
                  _isSearching = true;
                  _filteredFiles = List.from(_allFiles);
                });
              },
            ),
            IconButton(
              tooltip: appLocalizations.options,
              icon: const Icon(Icons.more_vert),
              onPressed: _showOptionsMenu,
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _filteredFiles.isEmpty
              ? Center(
                  child: Text(
                    appLocalizations.noLoggedData,
                    style: TextStyle(color: Theme.of(context).primaryColor),
                  ),
                )
              : Focus(
                  focusNode: _keyboardFocusNode,
                  canRequestFocus: !_isSearching && !_isSelectionMode,
                  autofocus: !_isSearching && !_isSelectionMode,
                  onKeyEvent: (node, event) => _handleKey(event),
                  child: RefreshIndicator(
                    onRefresh: _loadFiles,
                    child: ListView.builder(
                      itemCount: _filteredFiles.length,
                      itemBuilder: (context, index) {
                        final file = File(_filteredFiles[index].file.path);
                        final stat = file.statSync();
                        final fileName = file.uri.pathSegments.last;
                        final instrumentName =
                            _filteredFiles[index].instrumentName;
                        final recordingDuration =
                            _filteredFiles[index].recordingDuration;
                        final formattedDate =
                            DateFormat.yMMMd().add_jm().format(stat.modified);
                        final durationLine = recordingDuration != null
                            ? 'Recording: ${formatRecordingDuration(recordingDuration)}'
                            : null;
                        final subtitleLines = <String>[
                          '${(stat.size / 1024).toStringAsFixed(2)} KB',
                          if (durationLine != null) durationLine,
                          formattedDate,
                        ];
                        final bool keyboardSelected =
                            !_isSelectionMode && index == _selectedIndex;
                        final bool checked = _selectedPaths.contains(file.path);
                        final bool highlighted = keyboardSelected || checked;
                        return Padding(
                          key: _keyFor(file.path),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Material(
                            color: highlighted
                                ? primaryRed.withValues(alpha: 0.08)
                                : Theme.of(context).colorScheme.surface,
                            shape: RoundedRectangleBorder(
                              side: BorderSide(
                                  color: highlighted
                                      ? primaryRed
                                      : Colors.grey.shade300,
                                  width: 1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: InkWell(
                              onTap: () {
                                if (_isSelectionMode) {
                                  _togglePathSelection(file.path);
                                } else {
                                  setState(() => _selectedIndex = index);
                                  _openFile(file, instrumentName);
                                }
                              },
                              onLongPress: () {
                                if (!_isSelectionMode) {
                                  _enterSelectionMode(initialPath: file.path);
                                }
                              },
                              child: ListTile(
                                leading: _isSelectionMode
                                    ? Checkbox(
                                        value: checked,
                                        activeColor: primaryRed,
                                        onChanged: (_) =>
                                            _togglePathSelection(file.path),
                                      )
                                    : Image.asset(
                                        widget.instrumentIcons[widget
                                            .instrumentNames
                                            .indexOf(instrumentName)],
                                        color: primaryRed,
                                      ),
                                title: Text(fileName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                subtitle: Text(subtitleLines.join('\n')),
                                isThreeLine: true,
                                trailing: _isSelectionMode
                                    ? null
                                    : PopupMenuButton<String>(
                                        tooltip: appLocalizations.options,
                                        icon: const Icon(Icons.more_vert,
                                            color: Colors.black),
                                        onSelected: (value) async {
                                          if (value == appLocalizations.play) {
                                            _playFile(file, instrumentName);
                                          } else if (value ==
                                              appLocalizations.location) {
                                            final data = await _dataService
                                                .readDataFromFile(file);
                                            if (!context.mounted) return;
                                            double? latitude;
                                            double? longitude;
                                            if (data.isNotEmpty) {
                                              final lastRow = data.last;
                                              final soundMeterName =
                                                  appLocalizations.soundMeter;
                                              if (instrumentName
                                                      .toLowerCase() ==
                                                  soundMeterName
                                                      .toLowerCase()) {
                                                if (lastRow.length >= 5) {
                                                  latitude = _coordinateValue(
                                                      lastRow[3]);
                                                  longitude = _coordinateValue(
                                                      lastRow[4]);
                                                }
                                              } else if (lastRow.length >= 2) {
                                                // Existing behavior for other instruments.
                                                latitude = _coordinateValue(
                                                    lastRow[
                                                        lastRow.length - 2]);
                                                longitude = _coordinateValue(
                                                    lastRow[
                                                        lastRow.length - 1]);
                                              }
                                            }
                                            if (latitude == null ||
                                                longitude == null ||
                                                (latitude == 0 &&
                                                    longitude == 0)) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    appLocalizations
                                                        .noLocationDataAvailable,
                                                    style: TextStyle(
                                                        color:
                                                            snackBarContentColor),
                                                  ),
                                                  backgroundColor:
                                                      snackBarBackgroundColor,
                                                ),
                                              );
                                              return;
                                            }
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) => MapScreen(
                                                  latitude: latitude!,
                                                  longitude: longitude!,
                                                ),
                                              ),
                                            );
                                          } else if (value ==
                                              appLocalizations.share) {
                                            _dataService.shareFile(file.path);
                                          } else if (value ==
                                              appLocalizations.rename) {
                                            _renameFile(file);
                                          } else if (value ==
                                              appLocalizations.delete) {
                                            _deleteFile(file.path);
                                          }
                                        },
                                        itemBuilder: (BuildContext context) => [
                                          if (playableInstruments.contains(
                                              instrumentName.toLowerCase()))
                                            PopupMenuItem<String>(
                                              value: appLocalizations.play,
                                              child: ListTile(
                                                dense: true,
                                                leading: Icon(Icons.play_arrow,
                                                    color: primaryRed),
                                                title: Text(
                                                    appLocalizations.play,
                                                    style: const TextStyle(
                                                        color: Colors.black)),
                                              ),
                                            ),
                                          PopupMenuItem<String>(
                                            value: appLocalizations.location,
                                            child: ListTile(
                                              dense: true,
                                              leading: Icon(Icons.map,
                                                  color: primaryRed),
                                              title: Text(
                                                  appLocalizations.location,
                                                  style: const TextStyle(
                                                      color: Colors.black)),
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: appLocalizations.share,
                                            child: ListTile(
                                              dense: true,
                                              leading: Icon(Icons.share,
                                                  color: primaryRed),
                                              title: Text(
                                                  appLocalizations.share,
                                                  style: const TextStyle(
                                                      color: Colors.black)),
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: appLocalizations.rename,
                                            child: ListTile(
                                              dense: true,
                                              leading: Icon(
                                                  Icons
                                                      .drive_file_rename_outline,
                                                  color: primaryRed),
                                              title: Text(
                                                  appLocalizations.rename,
                                                  style: const TextStyle(
                                                      color: Colors.black)),
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: appLocalizations.delete,
                                            child: ListTile(
                                              dense: true,
                                              leading: Icon(Icons.delete,
                                                  color: primaryRed),
                                              title: Text(
                                                  appLocalizations.delete,
                                                  style: const TextStyle(
                                                      color: Colors.black)),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
    );
  }

  @override
  void dispose() {
    _keyboardFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  double? _coordinateValue(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.trim());
    }
    return null;
  }
}
