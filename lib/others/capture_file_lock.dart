import 'dart:io';

const captureFileLockName = '.pslab-capture.lock';

/// Coordinates filename changes by PSLab processes sharing a log directory.
/// Callers in the same process also serialize operations because Unix file locks
/// are process-scoped.
Future<T> withCaptureFileLock<T>(
    Directory directory, Future<T> Function() action) async {
  final lockPath = directory.uri.resolve(captureFileLockName);
  final lock = await File.fromUri(lockPath).open(mode: FileMode.append);
  try {
    await lock.lock(FileLock.blockingExclusive);
    return await action();
  } finally {
    // Closing releases the lock. Keep the file so waiters share the same inode.
    await lock.close();
  }
}
