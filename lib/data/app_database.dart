import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:jkgoingx/data/database_connection.dart';
import 'package:jkgoingx/data/tables.dart';

part 'app_database.g.dart';

/// Partial unique index guaranteeing at most one active session. Declared in
/// the schema via `@TableIndex.sql` (see tables.dart) and also created
/// idempotently here for databases created before schema v2.
const _singleActiveIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_sessions_single_active '
    'ON sessions ((1)) WHERE ended_at IS NULL';

/// Repairs a corrupt store holding several active sessions: the latest
/// starter (by started_at, then id) stays active; every earlier active
/// session is closed at the next active session's start. Must run before
/// [_singleActiveIndexSql] is (re)created.
const _repairMultipleActiveSessionsSql = '''
UPDATE sessions
SET ended_at = (
  SELECT MIN(later.started_at) FROM sessions later
  WHERE later.ended_at IS NULL
    AND (later.started_at > sessions.started_at
         OR (later.started_at = sessions.started_at AND later.id > sessions.id))
)
WHERE ended_at IS NULL
  AND EXISTS (
    SELECT 1 FROM sessions other
    WHERE other.ended_at IS NULL
      AND (other.started_at > sessions.started_at
           OR (other.started_at = sessions.started_at AND other.id > sessions.id))
  )
''';

/// DB-level integrity guards for stores created before the CHECK constraints
/// existed (SQLite cannot add CHECK to an existing table). Fresh v2 stores
/// carry real CHECK constraints from the schema; these triggers enforce the
/// same rules on upgraded stores.
const _integrityTriggerSql = [
  '''
CREATE TRIGGER IF NOT EXISTS trg_sessions_valid_insert
BEFORE INSERT ON sessions
WHEN NEW.ended_at IS NOT NULL AND NEW.ended_at < NEW.started_at
BEGIN SELECT RAISE(ABORT, 'sessions: ended_at before started_at'); END
''',
  '''
CREATE TRIGGER IF NOT EXISTS trg_sessions_valid_update
BEFORE UPDATE OF started_at, ended_at ON sessions
WHEN NEW.ended_at IS NOT NULL AND NEW.ended_at < NEW.started_at
BEGIN SELECT RAISE(ABORT, 'sessions: ended_at before started_at'); END
''',
  '''
CREATE TRIGGER IF NOT EXISTS trg_tasks_valid_insert
BEFORE INSERT ON tasks
WHEN length(trim(NEW.name)) < 1
BEGIN SELECT RAISE(ABORT, 'tasks: empty name'); END
''',
  '''
CREATE TRIGGER IF NOT EXISTS trg_tasks_valid_update
BEFORE UPDATE OF name ON tasks
WHEN length(trim(NEW.name)) < 1
BEGIN SELECT RAISE(ABORT, 'tasks: empty name'); END
''',
  '''
CREATE TRIGGER IF NOT EXISTS trg_topics_valid_insert
BEFORE INSERT ON topics
WHEN length(trim(NEW.name)) < 1
BEGIN SELECT RAISE(ABORT, 'topics: empty name'); END
''',
  '''
CREATE TRIGGER IF NOT EXISTS trg_topics_valid_update
BEFORE UPDATE OF name ON topics
WHEN length(trim(NEW.name)) < 1
BEGIN SELECT RAISE(ABORT, 'topics: empty name'); END
''',
];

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
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(_singleActiveIndexSql);
      for (final statement in _integrityTriggerSql) {
        await customStatement(statement);
      }
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Repair first: creating the unique index over a store that
        // somehow holds two active sessions would fail the whole upgrade.
        await customStatement(_repairMultipleActiveSessionsSql);
        await customStatement(_singleActiveIndexSql);
        for (final statement in _integrityTriggerSql) {
          await customStatement(statement);
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON;');
      await customStatement('PRAGMA busy_timeout = 5000;');
      // Safeguard for stores corrupted after creation (e.g. by an external
      // writer that dropped the index): repair, then (re)create the index
      // and guards. All statements are idempotent.
      await customStatement(_repairMultipleActiveSessionsSql);
      await customStatement(_singleActiveIndexSql);
      for (final statement in _integrityTriggerSql) {
        await customStatement(statement);
      }
    },
  );
}
