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
      void exclude(String path, {required bool isDirectory}) {
        if (isDirectory) {
          expect(Directory(path).existsSync(), isTrue);
        } else {
          expect(File(path).existsSync(), isTrue);
          files.add(path);
        }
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
}
