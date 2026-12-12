import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/ui/widgets/task_dialogs.dart';
import 'package:material_ui/material_ui.dart';

class _Clock implements Clock {
  DateTime now = DateTime(2026, 12, 12, 10, 0, 35);

  @override
  DateTime nowUtc() => now.toUtc();
}

void main() {
  testWidgets('Picking an end minute retains seconds for a running session', (
    tester,
  ) async {
    final clock = _Clock();
    final db = AppDatabase(NativeDatabase.memory());
    final service = DriftTimeTrackingService(db, clock: clock);
    final task = await service.createTask(name: 'Eskiz');
    final session = await service.startTask(task.id);
    clock.now = clock.now.add(const Duration(minutes: 1, seconds: 10));

    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final saved = showEditSessionDialog(
      context: tester.element(find.byType(Scaffold)),
      service: service,
      clock: clock,
      session: session,
    );
    await tester.pumpAndSettle();
    expect(find.text('10:01:45'), findsOneWidget);
    final picker = find.byTooltip('Bitiş saati seç');
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(TimePickerDialog)))
        .pop(const TimeOfDay(hour: 10, minute: 0));
    await tester.pumpAndSettle();
    expect(find.text('10:00:45'), findsOneWidget);
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(await saved, isTrue);
    final row = await db.select(db.sessions).getSingle();
    expect(row.endedAt! - row.startedAt, 10000);
    final cleanup = service.dispose();
    await tester.pumpAndSettle();
    await cleanup;
  });
}
