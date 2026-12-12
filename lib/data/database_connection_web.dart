import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Opens a browser-local WASM SQLite database backed by OPFS or IndexedDB.
DatabaseConnection openAppDatabaseConnection({
  String databaseName = 'jkgoingx',
  void Function(WasmDatabaseResult)? onWebResult,
}) {
  return driftDatabase(
    name: databaseName,
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('sqlite3.wasm'),
      driftWorker: Uri.parse('drift_worker.js'),
      onResult: onWebResult,
    ),
  );
}
