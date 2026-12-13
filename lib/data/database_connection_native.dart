import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:drift_flutter/drift_flutter.dart';
import 'package:jkgoingx/data/backup_exclusion.dart';
import 'package:path_provider/path_provider.dart';

/// Opens a local SQLite database stored inside the platform's
/// Application Support directory.
///
/// On iOS and macOS, both the dedicated database subdirectory and database
/// file are marked with `NSURLIsExcludedFromBackupKey` so records never leave
/// the device via cloud or system backups.
DatabaseConnection openAppDatabaseConnection({
  String databaseName = 'jkgoingx',
  void Function(WasmDatabaseResult)? onWebResult,
}) {
  return driftDatabase(
    name: databaseName,
    native: DriftNativeOptions(
      databasePath: () async {
        return prepareDatabasePath(
          await getApplicationSupportDirectory(),
          databaseName,
        );
      },
      setup: (db) {
        db.execute('PRAGMA foreign_keys = ON;');
      },
    ),
  );
}

/// Creates the file before SQLite opens it so the first launch is covered too.
Future<String> prepareDatabasePath(
  Directory supportDir,
  String databaseName, {
  bool Function(String, {required bool isDirectory}) exclude =
      excludePathFromBackup,
}) async {
  bool excluded(String path, {required bool isDirectory}) {
    try {
      return exclude(path, isDirectory: isDirectory);
    } catch (_) {
      return false;
    }
  }

  final dbDir = Directory.fromUri(supportDir.uri.resolve('$databaseName/'));
  await dbDir.create(recursive: true);
  // A failed backup-exclusion must be visible, but must never block opening.
  if (!excluded(dbDir.path, isDirectory: true) &&
      (Platform.isIOS || Platform.isMacOS)) {
    debugPrint(
      'JKGoingX: database directory could not be excluded from backup',
    );
  }

  final dbFile = File.fromUri(dbDir.uri.resolve('$databaseName.sqlite'));
  // File.create leaves existing contents intact.
  await dbFile.create();
  if (!excluded(dbFile.path, isDirectory: false) &&
      (Platform.isIOS || Platform.isMacOS)) {
    debugPrint('JKGoingX: database file could not be excluded from backup');
  }
  return dbFile.path;
}
