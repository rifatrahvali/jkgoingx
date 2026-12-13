import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/database_connection_native.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('jkgoingx_guards_');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test(
    'backup exclusion runs on the first file and preserves it on reopen',
    () async {
      final files = <String>[];
      bool exclude(String path, {required bool isDirectory}) {
        if (isDirectory) {
          expect(Directory(path).existsSync(), isTrue);
        } else {
          expect(File(path).existsSync(), isTrue);
          files.add(path);
        }
        return true;
      }

      final path = await prepareDatabasePath(temp, 'test', exclude: exclude);
      expect(files, [path]);
      await File(path).writeAsString('existing data');
      await prepareDatabasePath(temp, 'test', exclude: exclude);
      expect(files, [path, path]);
      expect(await File(path).readAsString(), 'existing data');
    },
  );

  test(
    'SQLite rejects a second active session after upgrading an existing store',
    () async {
      final file = File.fromUri(temp.uri.resolve('test.sqlite'));
      final original = AppDatabase(NativeDatabase(file));
      try {
        await original.customStatement('DROP INDEX idx_sessions_single_active');
        await original.customStatement("""
        INSERT INTO tasks (id, name, created_at) VALUES ('a', 'A', 0), ('b', 'B', 0)
      """);
        await original.customStatement("""
        INSERT INTO sessions (id, task_id, started_at) VALUES ('first', 'a', 1)
      """);
      } finally {
        await original.close();
      }

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      const insert = """
      INSERT INTO sessions (id, task_id, started_at) VALUES ('second', 'b', 2)
    """;
      await expectLater(
        db.customStatement(insert),
        throwsA(
          predicate<Object>(
            (e) => e.toString().contains('idx_sessions_single_active'),
          ),
        ),
      );
      await db.customStatement(
        "UPDATE sessions SET ended_at = 2 WHERE id = 'first'",
      );
      await db.customStatement(insert);
      expect(await db.select(db.sessions).get(), hasLength(2));
    },
  );

  test(
    'opening repairs a legacy store with multiple active sessions',
    () async {
      final file = File.fromUri(temp.uri.resolve('legacy.sqlite'));
      final original = AppDatabase(NativeDatabase(file));
      try {
        await original.customStatement('DROP INDEX idx_sessions_single_active');
        await original.customStatement("""
        INSERT INTO tasks (id, name, created_at) VALUES ('a', 'A', 0), ('b', 'B', 0), ('c', 'C', 0)
      """);
        await original.customStatement("""
        INSERT INTO sessions (id, task_id, started_at) VALUES
          ('s1', 'a', 1000), ('s2', 'b', 2000), ('s3', 'c', 3000)
      """);
      } finally {
        await original.close();
      }

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final sessions = await db.select(db.sessions).get();
      final byId = {for (final s in sessions) s.id: s};
      // Latest starter (s3) stays active; earlier actives close at the
      // next active session's start, with no data loss or overlap.
      expect(byId['s1']!.endedAt, 2000);
      expect(byId['s2']!.endedAt, 3000);
      expect(byId['s3']!.endedAt, isNull);
      // The unique index is back and rejects a second active session.
      await expectLater(
        db.customStatement("""
          INSERT INTO sessions (id, task_id, started_at) VALUES ('s4', 'a', 4000)
        """),
        throwsA(anything),
      );
    },
  );

  test('fresh store enforces CHECK constraints', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await expectLater(
      db.customStatement(
        "INSERT INTO tasks (id, name, created_at) VALUES ('x', '   ', 0)",
      ),
      throwsA(anything),
    );
    await db.customStatement(
      "INSERT INTO tasks (id, name, created_at) VALUES ('x', 'Geçerli', 100)",
    );
    await expectLater(
      db.customStatement("""
        INSERT INTO sessions (id, task_id, started_at, ended_at)
        VALUES ('bad', 'x', 200, 100)
      """),
      throwsA(anything),
    );
    // Boundary: ended_at == started_at is allowed (zero-duration session).
    await db.customStatement("""
      INSERT INTO sessions (id, task_id, started_at, ended_at)
      VALUES ('zero', 'x', 200, 200)
    """);
    expect(await db.select(db.sessions).get(), hasLength(1));
  });
}
