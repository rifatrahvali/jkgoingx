import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:jkgoingx/data/database_connection.dart';
import 'package:jkgoingx/data/tables.dart';

part 'app_database.g.dart';

/// Drift database storing topics, tasks, and work sessions strictly on-device.
@DriftDatabase(tables: [Topics, Tasks, Sessions])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  AppDatabase.open({
    String databaseName = 'jkgoingx',
    void Function(WasmDatabaseResult)? onWebResult,
  }) : super(
         openAppDatabaseConnection(
           databaseName: databaseName,
           onWebResult: onWebResult,
         ),
       );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
      // Also protect existing version-1 databases and independent writers.
      await customStatement('''
        CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_single_active
        ON sessions ((1)) WHERE ended_at IS NULL
      ''');
    },
  );
}
