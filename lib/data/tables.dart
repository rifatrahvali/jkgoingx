import 'package:drift/drift.dart';

/// Topic grouping table (`topics`).
@DataClassName('TopicRow')
class Topics extends Table {
  TextColumn get id => text()();

  TextColumn get name => text()();

  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (length(trim(name)) >= 1)'];
}

/// Trackable tasks table (`tasks`).
@DataClassName('TaskRow')
@TableIndex(name: 'idx_tasks_topic_id', columns: {#topicId})
class Tasks extends Table {
  TextColumn get id => text()();

  TextColumn get name => text()();

  TextColumn get topicId =>
      text().nullable().references(Topics, #id, onDelete: KeyAction.setNull)();

  IntColumn get createdAt => integer()();

  IntColumn get completedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (length(trim(name)) >= 1)',
    'CHECK (completed_at IS NULL OR completed_at >= created_at)',
  ];
}

/// Work sessions table (`sessions`).
@DataClassName('SessionRow')
@TableIndex(name: 'idx_sessions_task_id', columns: {#taskId})
@TableIndex(name: 'idx_sessions_ended_at', columns: {#endedAt})
@TableIndex(name: 'idx_sessions_started_at', columns: {#startedAt})
@TableIndex(name: 'idx_sessions_task_started', columns: {#taskId, #startedAt})
@TableIndex(name: 'idx_sessions_ended_started', columns: {#endedAt, #startedAt})
@TableIndex.sql(
  'CREATE UNIQUE INDEX idx_sessions_single_active '
  'ON sessions ((1)) WHERE ended_at IS NULL',
)
class Sessions extends Table {
  TextColumn get id => text()();

  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();

  IntColumn get startedAt => integer()();

  IntColumn get endedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (started_at >= 0)',
    'CHECK (ended_at IS NULL OR ended_at >= started_at)',
  ];
}
