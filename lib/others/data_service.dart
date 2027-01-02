import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:csv/csv.dart' as csv;
import 'package:file_picker/file_picker.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pslab/others/logger_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../providers/locator.dart';
import 'capture_file_lock.dart';
import 'recording_duration.dart';

enum RenameFileFailure {
  invalidName,
  sourceNotFound,
  alreadyExists,
  inspectionFailed,
  osError,
}

class RenameFileResult {
  final String? path;
  final RenameFileFailure? failure;

  const RenameFileResult._({this.path, this.failure});

  const RenameFileResult.success(String path) : this._(path: path);
  const RenameFileResult.failure(RenameFileFailure failure)
      : this._(failure: failure);

  bool get isSuccess => path != null;
}

class DataService {
  static Future<void> _fileNameQueue = Future<void>.value();
  static const _maxFileNameBytes = 255;
  AppLocalizations get appLocalizations => getIt.get<AppLocalizations>();

  bool _isSupportedFormat(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.csv') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.json');
  }

  Future<Directory> getInstrumentDirectory(String instrumentName) async {
    if (Platform.isAndroid) {
      final externalDir = await getExternalStorageDirectory();
      final directory = Directory('${externalDir?.path}/PSLab/$instrumentName');
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      return directory;
    } else if (Platform.isIOS ||
        Platform.isWindows ||
        Platform.isMacOS ||
        Platform.isLinux) {
      final dir = await getApplicationDocumentsDirectory();
      final directory = Directory('${dir.path}/PSLab/$instrumentName');
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      return directory;
    } else {
      throw UnsupportedError(appLocalizations.unsupportedPlatform);
    }
  }

  Future<File?> saveDataFile(String instrumentName, String fileName,
      List<List<dynamic>> data, String format) async {
    try {
      if (data.length <= 1) {
        logger.w('${appLocalizations.noDataRecorded} $fileName');
        return null;
      }
      final directory = await getInstrumentDirectory(instrumentName);

      String ext = format.toLowerCase();
      String finalFileName;
      if (fileName.isEmpty) {
        finalFileName =
            '${DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now())}.$ext';
      } else {
        finalFileName =
            fileName.endsWith('.$ext') ? fileName : '$fileName.$ext';
      }

      String fileContent;
      String upperFormat = format.toUpperCase();
      if (upperFormat == 'JSON') {
        fileContent = jsonEncode(data);
      } else if (upperFormat == 'TXT') {
        final codec = csv.Csv(fieldDelimiter: '\t');
        fileContent = codec.encode(data);
      } else {
        final codec = csv.Csv();
        fileContent = codec.encode(data);
      }

      final staging = await directory.createTemp('.pslab-save-');
      final File file;
      try {
        final stagedFile = File('${staging.path}/capture.tmp');
        await stagedFile.writeAsString(fileContent);
        file = await _serializeFileNameChange(
          directory,
          () => _publishUnusedFile(stagedFile, directory, finalFileName, ext),
        );
      } finally {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException catch (error) {
          logger.w('Could not remove temporary capture: $error');
        }
      }
      logger.i('${appLocalizations.csvFileSaved}: ${file.path}');

      if (Platform.isAndroid) {
        try {
          final externalDir = await getExternalStorageDirectory();
          final pslabDir = Directory('${externalDir?.path}/PSLab');

          final logEntries =
              <({String fileName, String instrument, DateTime modified})>[];
          if (await pslabDir.exists()) {
            for (final entity in pslabDir.listSync(followLinks: false)) {
              if (entity is! Directory) continue;
              final instrument = entity.path.split('/').last;
              for (final file in entity
                  .listSync(followLinks: false)
                  .whereType<File>()
                  .where((f) => _isSupportedFormat(f.path))) {
                logEntries.add((
                  fileName: file.path.split('/').last,
                  instrument: instrument,
                  modified: file.statSync().modified,
                ));
              }
            }
          }
          logEntries.sort((a, b) => b.modified.compareTo(a.modified));
          final widgetListData = logEntries
              .take(20)
              .map((e) => {'fileName': e.fileName, 'instrument': e.instrument})
              .toList();

          await HomeWidget.saveWidgetData<String>(
              'logs_json_key', jsonEncode(widgetListData));
          await HomeWidget.updateWidget(androidName: 'widget.WidgetReceiver');
        } catch (widgetError) {
          logger.w('Error during widget update: $widgetError');
        }
      }

      return file;
    } catch (e) {
      logger.e('${appLocalizations.csvSavingError}: $e');
      return null;
    }
  }

  Future<File> _publishUnusedFile(File stagedFile, Directory directory,
      String fileName, String extension) async {
    final stem = fileName.substring(0, fileName.length - extension.length - 1);
    for (var index = 1;; index++) {
      final name =
          index == 1 ? fileName : _withCollisionSuffix(stem, index, extension);
      final destination = '${directory.path}/$name';
      final type = await FileSystemEntity.type(destination, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        return stagedFile.rename(destination);
      }
    }
  }

  String _withCollisionSuffix(String stem, int index, String extension) {
    final suffix = ' ($index).$extension';
    var budget = _maxFileNameBytes - utf8.encode(suffix).length;
    final shortened = StringBuffer();
    for (final rune in stem.runes) {
      final character = String.fromCharCode(rune);
      budget -= utf8.encode(character).length;
      if (budget < 0) break;
      shortened.write(character);
    }
    return '$shortened$suffix';
  }

  Future<List<FileSystemEntity>> getSavedFiles(String instrumentName) async {
    try {
      final directory = await getInstrumentDirectory(instrumentName);
      final files = directory
          .listSync()
          .where((item) => _isSupportedFormat(item.path))
          .toList();
      files.sort(
          (a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      return files;
    } catch (e) {
      logger.e('${appLocalizations.csvGettingError}: $e');
      return [];
    }
  }

  Future<void> deleteFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        logger.i('${appLocalizations.fileDeleted}: $filePath');
      }
    } catch (e) {
      logger.e('${appLocalizations.csvDeletingError}: $e');
    }
  }

  String _extractFileName(String path) {
    final separatorPattern = Platform.isWindows ? RegExp(r'[\\/]') : '/';
    final segments =
        path.split(separatorPattern).where((s) => s.isNotEmpty).toList();
    return segments.isNotEmpty ? segments.last : '';
  }

  Future<bool?> _hasExactDirectoryEntry(Directory dir, String entryName) async {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (_extractFileName(entity.path) == entryName) {
          return true;
        }
      }
      return false;
    } catch (e) {
      logger.w('Failed to inspect directory entries in ${dir.path}: $e');
      return null;
    }
  }

  // Serialize local filename changes before acquiring the process-level lock.
  Future<T> _serializeFileNameChange<T>(
      Directory directory, Future<T> Function() action) {
    final completer = Completer<T>();
    _fileNameQueue = _fileNameQueue.then((_) async {
      try {
        completer.complete(await withCaptureFileLock(directory, action));
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<String?> renameFile(String filePath, String newBaseName) async {
    final result = await renameFileWithResult(filePath, newBaseName);
    return result.path;
  }

  Future<RenameFileResult> renameFileWithResult(
      String filePath, String newBaseName) async {
    final file = File(filePath);
    // Queue synchronously so concurrent renames run in call order.
    if (!file.existsSync()) {
      return const RenameFileResult.failure(RenameFileFailure.sourceNotFound);
    }
    return _serializeFileNameChange(file.parent, () async {
      try {
        if (!await file.exists()) {
          return const RenameFileResult.failure(
              RenameFileFailure.sourceNotFound);
        }

        final trimmed = newBaseName.trim().replaceAll(RegExp(r'[\\/]'), '');
        if (trimmed.isEmpty) {
          return const RenameFileResult.failure(RenameFileFailure.invalidName);
        }

        final currentFileName = _extractFileName(file.path);
        final dotIndex = currentFileName.lastIndexOf('.');
        final isSupportedDotfile =
            dotIndex == 0 && _isSupportedFormat(currentFileName);
        final extension = isSupportedDotfile
            ? currentFileName.substring(1)
            : (dotIndex > 0 && dotIndex < currentFileName.length - 1)
                ? currentFileName.substring(dotIndex + 1)
                : '';

        final newName = extension.isEmpty
            ? trimmed
            : (trimmed.toLowerCase().endsWith('.${extension.toLowerCase()}')
                ? trimmed
                : '$trimmed.$extension');

        final parentPath = file.parent.path;
        final newPath = parentPath.endsWith(Platform.pathSeparator) ||
                (Platform.isWindows && parentPath.endsWith('/'))
            ? '$parentPath$newName'
            : '$parentPath${Platform.pathSeparator}$newName';

        if (newName == currentFileName) {
          return RenameFileResult.success(filePath);
        }
        final destType =
            await FileSystemEntity.type(newPath, followLinks: false);
        if (destType != FileSystemEntityType.notFound) {
          final isSameFile = destType != FileSystemEntityType.directory &&
              await FileSystemEntity.identical(file.path, newPath);
          final isCaseOnlyRename =
              newName.toLowerCase() == currentFileName.toLowerCase();
          if (!isSameFile || !isCaseOnlyRename) {
            logger.w('Cannot rename: $newName already exists.');
            return const RenameFileResult.failure(
                RenameFileFailure.alreadyExists);
          }

          final hasExactDestEntry =
              await _hasExactDirectoryEntry(file.parent, newName);
          if (hasExactDestEntry == null) {
            logger.w(
                'Cannot verify destination directory for $newName; aborting rename.');
            return const RenameFileResult.failure(
                RenameFileFailure.inspectionFailed);
          }
          if (hasExactDestEntry) {
            logger.w('Cannot rename: $newName already exists.');
            return const RenameFileResult.failure(
                RenameFileFailure.alreadyExists);
          }
        }

        final renamed = await file.rename(newPath);
        logger.i('File renamed to ${renamed.path}');
        return RenameFileResult.success(renamed.path);
      } catch (e) {
        logger.e('Error renaming file: $e');
        return const RenameFileResult.failure(RenameFileFailure.osError);
      }
    }).onError<FileSystemException>((error, _) {
      logger.w('Could not lock capture directory: $error');
      return const RenameFileResult.failure(RenameFileFailure.inspectionFailed);
    });
  }

  Future<void> deleteAllFiles(String instrumentName) async {
    try {
      final directory = await getInstrumentDirectory(instrumentName);
      if (await directory.exists()) {
        await _serializeFileNameChange(directory, () async {
          await for (final entry in directory.list(followLinks: false)) {
            if ((entry is File || entry is Link) &&
                _isSupportedFormat(entry.path)) {
              await entry.delete();
            }
          }
        });
        logger.i('All files for $instrumentName deleted.');
      }
    } catch (e) {
      logger.e('Error deleting all files for $instrumentName: $e');
    }
  }

  Future<void> shareFile(String filePath) async {
    await shareFiles([filePath]);
  }

  Future<void> shareFiles(List<String> filePaths) async {
    if (filePaths.isEmpty) {
      return;
    }
    try {
      final files = filePaths.map(XFile.new).toList();
      await SharePlus.instance.share(
        ShareParams(files: files, text: appLocalizations.sharingMessage),
      );
    } catch (e) {
      logger.e('${appLocalizations.sharingError}: $e');
    }
  }

  Future<(List<List<dynamic>>, String, String)?> pickAndReadFile(
      List<String> allowedInstruments) async {
    try {
      logger.i(
          'Opening file picker. Allowed instruments count: ${allowedInstruments.length}');
      final result = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv', 'txt', 'json'],
      );

      if (result != null && result.path != null) {
        final file = File(result.path!);
        final fileName = result.name;
        logger.i('File selected: ${file.path}');

        final data = await readDataFromFile(file);

        if (data.length < 2) {
          logger.w('Validation Failed: Imported file has insufficient rows.');
          return (<List<dynamic>>[], '', fileName);
        }

        String detectedInstrument = '';
        if (data[0].isNotEmpty) {
          detectedInstrument = data[0][0].toString().toLowerCase().trim();
        }

        String? matchedInstrument =
            allowedInstruments.cast<String?>().firstWhere(
                  (inst) => inst!.toLowerCase() == detectedInstrument,
                  orElse: () => null,
                );

        if (matchedInstrument == null && data.length > 1) {
          final fileHeaders =
              data[1].map((e) => e.toString().toLowerCase().trim()).toList();
          for (String allowedInst in allowedInstruments) {
            if (_verifyInstrumentHeaders(allowedInst, fileHeaders)) {
              matchedInstrument = allowedInst;
              logger.i(
                  'Matched instrument "$matchedInstrument" via header fallback.');
              break;
            }
          }
        }

        if (matchedInstrument == null) {
          logger.w(
              'Validation Failed: "$detectedInstrument" is not allowed here.');
          return (<List<dynamic>>[], detectedInstrument, fileName);
        }

        if (!_isValidFormat(data, matchedInstrument)) {
          logger.w('File format validation failed for $matchedInstrument.');
          return (<List<dynamic>>[], matchedInstrument, fileName);
        }

        return (data, matchedInstrument, fileName);
      }
    } catch (e) {
      logger.e('${appLocalizations.csvPickingError}: $e');
    }
    return null;
  }

  bool _isValidFormat(List<List<dynamic>> data, String detectedInstrument) {
    int headerIndex = 1;

    if (data.length <= headerIndex) {
      logger.w('Validation Failed: No data found after headers.');
      return false;
    }
    final headers = data[headerIndex]
        .map((e) => e.toString().toLowerCase().trim())
        .toList();
    logger.i('Extracted file headers: $headers');

    bool hasRequiredColumns =
        _verifyInstrumentHeaders(detectedInstrument, headers);
    if (!hasRequiredColumns) return false;

    int expectedColumnCount = data[headerIndex].length;
    logger.i('Expecting all data rows to have $expectedColumnCount columns.');

    for (int i = headerIndex + 1; i < data.length; i++) {
      if (data[i].isEmpty) continue;

      if (data[i].length != expectedColumnCount) {
        logger.w(
            'Validation Failed at Row $i: Column mismatch. Expected $expectedColumnCount, got ${data[i].length}.');
        logger.w('Problematic Row Data: ${data[i]}');
        return false;
      }
    }

    return true;
  }

  bool _verifyInstrumentHeaders(String instrument, List<String> fileHeaders) {
    final Map<String, List<String>> requiredColumns = {
      appLocalizations.accelerometer.toLowerCase(): [
        'timestamp',
        'datetime',
        'readingsx',
        'readingsy',
        'readingsz'
      ],
      appLocalizations.barometer.toLowerCase(): [
        'timestamp',
        'datetime',
        'pressure',
        'altitude'
      ],
      appLocalizations.compass.toLowerCase(): [
        'timestamp',
        'datetime',
        'bx',
        'by',
        'bz',
        'degree'
      ],
      appLocalizations.gasSensor.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings',
        'active gas'
      ],
      appLocalizations.gyroscope.toLowerCase(): [
        'timestamp',
        'datetime',
        'readingsx',
        'readingsy',
        'readingsz'
      ],
      appLocalizations.logicAnalyzer.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings',
        'maxy',
        'miny',
        'channels',
        'edges'
      ],
      appLocalizations.luxMeter.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings'
      ],
      appLocalizations.multimeter.toLowerCase(): [
        'timestamp',
        'datetime',
        'mode',
        'reading',
        'unit'
      ],
      appLocalizations.oledDisplayTitle.toLowerCase(): [
        'timestamp',
        'datetime',
        'framebufferhex'
      ],
      appLocalizations.oscilloscope.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings',
        'channels',
        'xaxisscale',
        'yaxisscale'
      ],
      appLocalizations.powerSource.toLowerCase(): [
        'timestamp',
        'datetime',
        'pv1',
        'pv2',
        'pv3',
        'pcs'
      ],
      appLocalizations.roboticArmTitle.toLowerCase(): [
        'timestamp',
        'servo1',
        'servo2',
        'servo3',
        'servo4',
        'datetime'
      ],
      appLocalizations.soundMeter.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings'
      ],
      appLocalizations.thermometer.toLowerCase(): [
        'timestamp',
        'datetime',
        'readings'
      ],
      appLocalizations.waveGenerator.toLowerCase(): [
        'timestamp',
        'datetime',
        'waveform data'
      ],
    };

    final required = requiredColumns[instrument.toLowerCase()];

    if (required == null) return true;
    for (String col in required) {
      if (!fileHeaders.any((header) => header == col)) {
        logger
            .w('Missing required column "$col" for instrument "$instrument".');
        return false;
      }
    }

    return true;
  }

  Future<List<List<dynamic>>> readDataFromFile(File file) async {
    try {
      final extension = file.path.split('.').last.toLowerCase();

      if (extension == 'json') {
        final content = await file.readAsString();

        try {
          final decoded = jsonDecode(content) as List<dynamic>;

          return decoded.map((row) {
            return (row as List<dynamic>).map((cell) {
              if (cell is String) {
                return num.tryParse(cell) ?? cell;
              }
              return cell;
            }).toList();
          }).toList();
        } catch (e) {
          logger.w(
              'JSON parse failed. Falling back to CSV parser for corrupted file. Error: $e');

          final codec = csv.Csv(dynamicTyping: true);
          final lines = const LineSplitter().convert(content);
          final List<List<dynamic>> rows = [];

          for (final line in lines) {
            final parsedRow = codec.decode(line);
            if (parsedRow.isNotEmpty) {
              rows.add(parsedRow.first);
            }
          }
          return rows;
        }
      } else {
        final lines = file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter());

        final List<List<dynamic>> rows = [];

        final codec = extension == 'txt'
            ? csv.Csv(fieldDelimiter: '\t', dynamicTyping: true)
            : csv.Csv(dynamicTyping: true);

        await for (final line in lines) {
          final parsedRow = codec.decode(line);
          if (parsedRow.isNotEmpty) {
            rows.add(parsedRow.first);
          }
        }
        return rows;
      }
    } catch (e) {
      logger.e('${appLocalizations.csvReadingError}: $e');
      return [];
    }
  }

  void writeMetaData(String instrumentName, List<List<dynamic>> data,
      {String? extraMetadata, Duration? recordingDuration}) {
    if (data.isNotEmpty && data[0].isNotEmpty && data[0][0] == instrumentName) {
      return;
    }

    final now = DateTime.now();
    final sdf = DateFormat('yyyy-MM-dd HH:mm:ss');
    final metaDataTime = sdf.format(now);
    final resolvedDuration =
        recordingDuration ?? computeRecordingDurationFromData(data);
    final metaData = <dynamic>[
      instrumentName,
      metaDataTime.split(' ')[0],
      metaDataTime.split(' ')[1],
      if (resolvedDuration != null) resolvedDuration.inMilliseconds,
      if (extraMetadata != null) extraMetadata,
    ];
    data.insert(0, metaData);
  }

  Future<Duration?> computeRecordingDurationFromFile(File file) async {
    try {
      final extension = file.path.split('.').last.toLowerCase();
      if (extension == 'json') {
        final data = await readDataFromFile(file);
        return computeRecordingDurationFromData(data);
      }

      final lines = await file.readAsLines();
      if (lines.isEmpty) {
        return null;
      }

      final codec = extension == 'txt'
          ? csv.Csv(fieldDelimiter: '\t', dynamicTyping: true)
          : csv.Csv(dynamicTyping: true);
      final firstRow = codec.decode(lines.first).first;
      final fromMeta = durationFromMetadataMilliseconds(
        firstRow.length >= 4 ? firstRow[3] : null,
      );
      if (fromMeta != null) {
        return fromMeta;
      }

      int headerIndex = -1;
      int timestampColumn = -1;
      double? minTimestamp;
      double? maxTimestamp;

      for (int i = 0; i < lines.length; i++) {
        final parsed = codec.decode(lines[i]);
        if (parsed.isEmpty) {
          continue;
        }
        final row = parsed.first;
        if (row.isEmpty) {
          continue;
        }

        if (headerIndex < 0) {
          for (int j = 0; j < row.length; j++) {
            if (row[j].toString().toLowerCase() == 'timestamp') {
              headerIndex = i;
              timestampColumn = j;
              break;
            }
          }
          continue;
        }

        if (row.length <= timestampColumn) {
          continue;
        }
        final timestamp = double.tryParse(row[timestampColumn].toString());
        if (timestamp == null) {
          continue;
        }
        minTimestamp =
            minTimestamp == null ? timestamp : min(minTimestamp, timestamp);
        maxTimestamp =
            maxTimestamp == null ? timestamp : max(maxTimestamp, timestamp);
      }

      if (minTimestamp == null || maxTimestamp == null) {
        return null;
      }

      final deltaMs = (maxTimestamp - minTimestamp).round();
      if (deltaMs < 0) {
        return null;
      }
      return Duration(milliseconds: deltaMs);
    } catch (e) {
      logger.e('Error computing recording duration: $e');
      return null;
    }
  }
}
