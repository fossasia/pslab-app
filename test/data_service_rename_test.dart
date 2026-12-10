import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pslab/l10n/app_localizations.dart';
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
    expect(entries, contains('Sample.csv'));
    expect(entries.length, 1);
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
