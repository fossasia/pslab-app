import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
import 'package:pslab/others/capture_file_lock.dart';
import 'package:pslab/others/data_service.dart';
import 'package:pslab/providers/locator.dart';

void main() {
  late Directory tempDir;
  late DataService service;

  String joinPath(String dir, String name) =>
      '$dir${Platform.pathSeparator}$name';

  setUp(() async {
    registerAppLocalizations(
      await AppLocalizations.delegate.load(const Locale('en')),
    );
    tempDir = await Directory.systemTemp.createTemp('pslab_rename_test_');
    service = DataService();
  });

  tearDown(() async {
    await getIt.reset();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('renames normal CSV file and preserves platform path separators',
      () async {
    final original = File(joinPath(tempDir.path, 'measurement.csv'));
    await original.writeAsString('a,b\n1,2\n');

    final result = await service.renameFile(original.path, 'renamed');
    final expectedPath = joinPath(tempDir.path, 'renamed.csv');

    expect(result, expectedPath);
    expect(await original.exists(), isFalse);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'a,b\n1,2\n');
  });

  test('handles same-name rename with and without extension', () async {
    final original = File(joinPath(tempDir.path, 'measurement.csv'));
    await original.writeAsString('payload');

    final withoutExt = await service.renameFile(original.path, 'measurement');
    expect(withoutExt, original.path);
    expect(await original.exists(), isTrue);

    final withExt = await service.renameFile(original.path, 'measurement.csv');
    expect(withExt, original.path);
    expect(await original.exists(), isTrue);
    expect(await original.readAsString(), 'payload');
  });

  test('renames extensionless files without fabricating an extension',
      () async {
    final original = File(joinPath(tempDir.path, 'measurement'));
    await original.writeAsString('raw');

    final result = await service.renameFile(original.path, 'renamed');
    final expectedPath = joinPath(tempDir.path, 'renamed');

    expect(result, expectedPath);
    expect(await original.exists(), isFalse);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'raw');
  });

  test('ignores dots in parent directory names', () async {
    final dottedDir =
        await Directory(joinPath(tempDir.path, 'recordings.v1.2')).create();

    final noExt = File(joinPath(dottedDir.path, 'measurement'));
    await noExt.writeAsString('noext');
    final noExtResult = await service.renameFile(noExt.path, 'updated');
    final expectedNoExt = joinPath(dottedDir.path, 'updated');
    expect(noExtResult, expectedNoExt);
    expect(await noExt.exists(), isFalse);
    expect(await File(expectedNoExt).exists(), isTrue);

    final withExt = File(joinPath(dottedDir.path, 'sample.csv'));
    await withExt.writeAsString('csv');
    final withExtResult = await service.renameFile(withExt.path, 'renamed');
    final expectedWithExt = joinPath(dottedDir.path, 'renamed.csv');
    expect(withExtResult, expectedWithExt);
    expect(await withExt.exists(), isFalse);
    expect(await File(expectedWithExt).exists(), isTrue);
  });

  test('handles dotfiles with and without extensions', () async {
    final dotOnly = File(joinPath(tempDir.path, '.hidden'));
    await dotOnly.writeAsString('dot');
    final dotResult = await service.renameFile(dotOnly.path, '.renamed');
    final expectedDot = joinPath(tempDir.path, '.renamed');
    expect(dotResult, expectedDot);
    expect(await dotOnly.exists(), isFalse);
    expect(await File(expectedDot).exists(), isTrue);

    final dotWithExt = File(joinPath(tempDir.path, '.hidden.csv'));
    await dotWithExt.writeAsString('dotcsv');
    final dotExtResult = await service.renameFile(dotWithExt.path, 'visible');
    final expectedDotExt = joinPath(tempDir.path, 'visible.csv');
    expect(dotExtResult, expectedDotExt);
    expect(await dotWithExt.exists(), isFalse);
    expect(await File(expectedDotExt).exists(), isTrue);
  });

  test('preserves final extension on multi-extension filenames', () async {
    final original = File(joinPath(tempDir.path, 'measurement.backup.csv'));
    await original.writeAsString('multi');

    final result = await service.renameFile(original.path, 'archive');
    final expectedPath = joinPath(tempDir.path, 'archive.csv');

    expect(result, expectedPath);
    expect(await original.exists(), isFalse);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'multi');
  });

  test('rejects rename when destination file already exists', () async {
    final source = File(joinPath(tempDir.path, 'source.csv'));
    final existing = File(joinPath(tempDir.path, 'target.csv'));
    await source.writeAsString('src');
    await existing.writeAsString('dst');

    final result = await service.renameFile(source.path, 'target');
    expect(result, isNull);

    if (Platform.isWindows) {
      final caseDup = await service.renameFile(source.path, 'TARGET');
      expect(caseDup, isNull);
    }

    expect(await source.exists(), isTrue);
    expect(await source.readAsString(), 'src');
    expect(await existing.exists(), isTrue);
    expect(await existing.readAsString(), 'dst');
  });

  test('allows case-only rename of the same file safely', () async {
    final original = File(joinPath(tempDir.path, 'sample.csv'));
    await original.writeAsString('case');

    final result = await service.renameFile(original.path, 'Sample');
    final expectedPath = joinPath(tempDir.path, 'Sample.csv');

    expect(result, expectedPath);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'case');

    final entries = tempDir
        .listSync()
        .map((e) => e.path.split(Platform.pathSeparator).last);
    expect(entries, unorderedEquals(['Sample.csv', captureFileLockName]));
  });

  test('renames to unicode filenames cleanly', () async {
    final original = File(joinPath(tempDir.path, 'measurement.csv'));
    await original.writeAsString('uni');

    final result = await service.renameFile(original.path, 'माप_1');
    final expectedPath = joinPath(tempDir.path, 'माप_1.csv');

    expect(result, expectedPath);
    expect(await original.exists(), isFalse);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'uni');
  });

  Future<bool> createHardLink(String linkPath, String targetPath) async {
    final result = Platform.isWindows
        ? await Process.run('cmd', ['/c', 'mklink', '/H', linkPath, targetPath])
        : await Process.run('ln', [targetPath, linkPath]);
    return result.exitCode == 0;
  }

  test('rejects rename when a directory with the destination name exists',
      () async {
    final source = File(joinPath(tempDir.path, 'source.csv'));
    final existingDir =
        await Directory(joinPath(tempDir.path, 'target.csv')).create();
    await source.writeAsString('src');

    final result = await service.renameFile(source.path, 'target');

    expect(result, isNull);
    expect(await source.exists(), isTrue);
    expect(await source.readAsString(), 'src');
    expect(await existingDir.exists(), isTrue);
  });

  test('rejects rename when a differently named hard link exists', () async {
    final source = File(joinPath(tempDir.path, 'sample.csv'));
    final aliasPath = joinPath(tempDir.path, 'alias.csv');
    await source.writeAsString('shared');

    final created = await createHardLink(aliasPath, source.path);
    if (!created) {
      markTestSkipped('Platform or filesystem does not support hard links.');
      return;
    }

    final result = await service.renameFile(source.path, 'alias');

    expect(result, isNull);
    expect(await source.exists(), isTrue);
    expect(await File(aliasPath).exists(), isTrue);
    expect(await source.readAsString(), 'shared');
  });

  test(
      'rejects case-only rename when a case-differing hard link exists on a case-sensitive filesystem',
      () async {
    final source = File(joinPath(tempDir.path, 'sample.csv'));
    final upperPath = joinPath(tempDir.path, 'Sample.csv');
    await source.writeAsString('shared');

    final created = await createHardLink(upperPath, source.path);
    final entries = tempDir
        .listSync(followLinks: false)
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList();
    if (!created || entries.length < 2) {
      markTestSkipped(
          'Filesystem is case-insensitive or does not allow case-differing hard links in the same directory.');
      return;
    }

    final result = await service.renameFile(source.path, 'Sample');

    expect(result, isNull);
    expect(await source.exists(), isTrue);
    expect(await File(upperPath).exists(), isTrue);
    expect(
        tempDir
            .listSync(followLinks: false)
            .map((e) => e.path.split(Platform.pathSeparator).last),
        containsAll(['sample.csv', 'Sample.csv']));
  });

  test('rejects rename when a differently named symbolic link exists',
      () async {
    final source = File(joinPath(tempDir.path, 'sample.csv'));
    final linkPath = joinPath(tempDir.path, 'link.csv');
    await source.writeAsString('linked');

    try {
      await Link(linkPath).create(source.path);
    } on FileSystemException catch (e) {
      markTestSkipped(
          'Platform does not allow creating symbolic links in this environment: ${e.message}');
      return;
    }

    final result = await service.renameFile(source.path, 'link');

    expect(result, isNull);
    expect(await source.exists(), isTrue);
    expect(await FileSystemEntity.type(linkPath, followLinks: false),
        FileSystemEntityType.link);
  });

  test(
      'rejects case-only rename when a case-differing symbolic link exists on a case-sensitive filesystem',
      () async {
    final source = File(joinPath(tempDir.path, 'sample.csv'));
    final upperLinkPath = joinPath(tempDir.path, 'Sample.csv');
    await source.writeAsString('linked');

    try {
      await Link(upperLinkPath).create(source.path);
    } on FileSystemException catch (e) {
      markTestSkipped(
          'Filesystem is case-insensitive or symbolic links are not permitted: ${e.message}');
      return;
    }

    final entries = tempDir
        .listSync(followLinks: false)
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList();
    if (entries.length < 2) {
      markTestSkipped(
          'Filesystem is case-insensitive and does not allow case-differing symlinks in the same directory.');
      return;
    }

    final result = await service.renameFile(source.path, 'Sample');

    expect(result, isNull);
    expect(await source.exists(), isTrue);
    expect(await FileSystemEntity.type(upperLinkPath, followLinks: false),
        FileSystemEntityType.link);
  });

  test('preserves extension on supported dotfiles (.csv, .CSV, .txt, .json)',
      () async {
    const supportedDotfiles = ['.csv', '.CSV', '.txt', '.json'];
    for (var i = 0; i < supportedDotfiles.length; i++) {
      final ext = supportedDotfiles[i];
      final dotFile = File(joinPath(tempDir.path, ext));
      await dotFile.writeAsString('data-$ext');

      final baseName = 'renamed_$i';
      final result = await service.renameFile(dotFile.path, baseName);
      final expectedPath = joinPath(tempDir.path, '$baseName$ext');

      expect(result, expectedPath);
      expect(await File(expectedPath).exists(), isTrue);
      expect(await File(expectedPath).readAsString(), 'data-$ext');
      expect(await dotFile.exists(), isFalse);
    }
  });

  test('preserves literal backslashes in filenames on POSIX systems', () async {
    if (Platform.isWindows) {
      markTestSkipped(
          'Backslash is a path separator on Windows, not a literal filename character.');
      return;
    }

    final source = File(joinPath(tempDir.path, r'a\b.csv'));
    await source.writeAsString('posix-backslash');

    final result = await service.renameFile(source.path, 'b');
    final expectedPath = joinPath(tempDir.path, 'b.csv');

    expect(result, expectedPath);
    expect(await source.exists(), isFalse);
    expect(await File(expectedPath).exists(), isTrue);
    expect(await File(expectedPath).readAsString(), 'posix-backslash');
  });

  test(
      'serializes concurrent in-process renames to avoid overwriting destination',
      () async {
    final first = File(joinPath(tempDir.path, 'first.csv'));
    final second = File(joinPath(tempDir.path, 'second.csv'));
    await first.writeAsString('first-content');
    await second.writeAsString('second-content');

    final results = await Future.wait([
      service.renameFileWithResult(first.path, 'target'),
      service.renameFileWithResult(second.path, 'target'),
    ]);

    final successes = results.where((r) => r.isSuccess).toList();
    final failures = results.where((r) => !r.isSuccess).toList();

    expect(successes, hasLength(1));
    expect(failures, hasLength(1));
    expect(failures.single.failure, RenameFileFailure.alreadyExists);

    final target = File(joinPath(tempDir.path, 'target.csv'));
    expect(await target.exists(), isTrue);
    expect(await target.readAsString(), 'first-content');
    expect(await first.exists(), isFalse);
    expect(await second.exists(), isTrue);
    expect(await second.readAsString(), 'second-content');
  });

  test('renameFileWithResult distinguishes failure reasons', () async {
    final missingPath = joinPath(tempDir.path, 'missing.csv');
    final missingResult =
        await service.renameFileWithResult(missingPath, 'new');
    expect(missingResult.isSuccess, isFalse);
    expect(missingResult.failure, RenameFileFailure.sourceNotFound);

    final source = File(joinPath(tempDir.path, 'source.csv'));
    final existing = File(joinPath(tempDir.path, 'existing.csv'));
    await source.writeAsString('src');
    await existing.writeAsString('dst');

    final invalidResult =
        await service.renameFileWithResult(source.path, '   ');
    expect(invalidResult.isSuccess, isFalse);
    expect(invalidResult.failure, RenameFileFailure.invalidName);

    final collisionResult =
        await service.renameFileWithResult(source.path, 'existing');
    expect(collisionResult.isSuccess, isFalse);
    expect(collisionResult.failure, RenameFileFailure.alreadyExists);

    if (Platform.isWindows) {
      final osErrorResult =
          await service.renameFileWithResult(source.path, 'bad:name');
      expect(osErrorResult.isSuccess, isFalse);
      expect(osErrorResult.failure, RenameFileFailure.osError);
    }
  });

  test(
      'renameFileWithResult reports inspectionFailed instead of alreadyExists when directory listing fails',
      () async {
    if (Platform.isWindows) {
      markTestSkipped(
          'POSIX chmod directory permissions are not applicable on Windows.');
      return;
    }

    final uidResult = Process.runSync('id', ['-u']);
    if (uidResult.exitCode == 0 && uidResult.stdout.toString().trim() == '0') {
      markTestSkipped('Root bypasses chmod directory read restrictions.');
      return;
    }

    final source = File(joinPath(tempDir.path, 'sample.csv'));
    await source.writeAsString('original');
    final upperLinkPath = joinPath(tempDir.path, 'Sample.csv');

    if (!await createHardLink(upperLinkPath, source.path)) {
      markTestSkipped('Filesystem does not support hard links.');
      return;
    }

    final entries = tempDir
        .listSync(followLinks: false)
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList();
    if (entries.length < 2) {
      markTestSkipped(
          'Filesystem is case-insensitive and does not allow case-differing hard links.');
      return;
    }

    final chmodRes = Process.runSync('chmod', ['0111', tempDir.path]);
    if (chmodRes.exitCode != 0) {
      markTestSkipped('Unable to set chmod 0111 on temporary directory.');
      return;
    }

    try {
      final result = await service.renameFileWithResult(source.path, 'Sample');
      expect(result.isSuccess, isFalse);
      expect(result.failure, RenameFileFailure.inspectionFailed);
      expect(await source.exists(), isTrue);
    } finally {
      Process.runSync('chmod', ['0755', tempDir.path]);
    }
  });

  test('rejects empty, whitespace, separator-only, and invalid filenames',
      () async {
    final original = File(joinPath(tempDir.path, 'valid.csv'));
    await original.writeAsString('keep');

    expect(await service.renameFile(original.path, ''), isNull);
    expect(await service.renameFile(original.path, '   '), isNull);
    expect(await service.renameFile(original.path, '///\\\\'), isNull);
    if (Platform.isWindows) {
      expect(await service.renameFile(original.path, 'bad:name'), isNull);
    }

    expect(await original.exists(), isTrue);
    expect(await original.readAsString(), 'keep');
  });
}
