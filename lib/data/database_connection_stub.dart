import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Opens a platform-appropriate Drift [DatabaseConnection].
DatabaseConnection openAppDatabaseConnection({
  String databaseName = 'jkgoingx',
  void Function(WasmDatabaseResult)? onWebResult,
}) {
  throw UnsupportedError(
    'Database connection is not supported on this platform.',
  );
}
