import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/storage/app_storage.dart';

/// Redirects [AppStorage] (database, blobs, updates, ...) to a throwaway
/// directory for the lifetime of the calling test file, so tests never read or
/// write the real `~/Zwanane` data (which would also sync to peers).
///
/// Call once from `main()`; cleanup is registered automatically.
Directory useTempStorage() {
  final dir = Directory.systemTemp.createTempSync('zwanane_test_');
  AppStorage.instance.overrideRootDirForTesting(dir);

  tearDownAll(() {
    AppStorage.instance.overrideRootDirForTesting(null);
    if (dir.existsSync()) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {
        // Best-effort cleanup; the OS clears the temp directory eventually.
      }
    }
  });

  return dir;
}
