import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/ui/app.dart';
import 'package:jkgoingx/ui/widgets/task_dialogs.dart';
import 'package:material_ui/material_ui.dart';

class _Clock implements Clock {
  // Form fields use local wall time even if the database stores UTC.
  DateTime now = DateTime(2026, 12, 12, 10);

  @override
  DateTime nowUtc() => now.toUtc();
}

void _driftTest(
  String description,
  Future<void> Function(
    WidgetTester,
    DriftTimeTrackingService,
    _Clock,
    String,
    AppDatabase,
  )
  scenario, {
  Size size = const Size(1100, 900),
}) {
  testWidgets(description, (tester) async {
    await tester.binding.setSurfaceSize(size);
    final clock = _Clock();
    final db = AppDatabase(NativeDatabase.memory());
    final service = DriftTimeTrackingService(db, clock: clock);
    try {
      final task = await service.createTask(name: 'Eskiz');
      await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
      await tester.pumpAndSettle();
      await scenario(tester, service, clock, task.id, db);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final cleanup = service.dispose();
      await tester.pumpAndSettle();
      await cleanup;
      await tester.binding.setSurfaceSize(null);
    }
  });
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('Web notice explains both browser-local storage and data loss', () {
    expect(
      localStorageNotice(isWeb: true),
      'Kayıtların bu tarayıcıda yerel olarak saklanır. '
      'Tarayıcı verilerini temizlersen kayıtların da silinir.',
    );
  });

  _driftTest('Editing session end rejects overlap then updates total', (
    tester,
    service,
    clock,
    id,
    db,
  ) async {
    final first = await service.startTask(id);
    clock.now = DateTime(2026, 12, 12, 10, 15);
    await service.stopActiveSession();
    clock.now = DateTime(2026, 12, 12, 10, 30);
    await service.startTask(id);
    clock.now = DateTime(2026, 12, 12, 10, 55);
    await service.stopActiveSession();
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Eskiz'));
    expect(find.text('40 dk'), findsWidgets);
    await _tap(tester, find.byKey(ValueKey('session_${first.id}')));
    final end = find.widgetWithText(TextField, 'Bitiş saati');
    await tester.enterText(end, '10:35');
    await _tap(tester, find.text('Kaydet'));
    expect(
      find.text('Seçilen zaman aralığı başka bir oturumla çakışıyor.'),
      findsOneWidget,
    );
    expect(
      (await db.select(db.sessions).get())
          .singleWhere((s) => s.id == first.id)
          .endedAt,
      DateTime(2026, 12, 12, 10, 15).millisecondsSinceEpoch,
    );
    await tester.enterText(end, '10:10');
    await _tap(tester, find.text('Kaydet'));
    expect(find.text('Oturumu düzenle'), findsNothing);
    expect(find.text('35 dk'), findsWidgets);
    final sessions = await db.select(db.sessions).get();
    expect(sessions, hasLength(2));
    expect(
      sessions.singleWhere((s) => s.id == first.id).endedAt,
      DateTime(2026, 12, 12, 10, 10).millisecondsSinceEpoch,
    );
  });

  _driftTest('Task menu persists name and new topic on the same task', (
    tester,
    service,
    clock,
    id,
    db,
  ) async {
    await _tap(tester, find.text('Eskiz'));
    await _tap(tester, find.byTooltip('Görev menüsü'));
    await _tap(tester, find.text('Ad değiştir'));
    await tester.enterText(find.byType(TextField), 'Portre');
    await _tap(tester, find.text('Kaydet'));
    expect(find.text('Portre'), findsNWidgets(2));
    await _tap(tester, find.byTooltip('Görev menüsü'));
    await _tap(tester, find.text('Konu değiştir'));
    await _tap(tester, find.text('Yeni konu'));
    await tester.enterText(find.byType(TextField), 'Çizim');
    await _tap(tester, find.text('Kaydet'));
    expect(find.text('Çizim'), findsWidgets);
    final task = await db.select(db.tasks).getSingle();
    final topic = await db.select(db.topics).getSingle();
    expect(task.id, id);
    expect(task.topicId, topic.id);
    expect(task.name, 'Portre');
    expect(topic.name, 'Çizim');
  });

  _driftTest('Two taps before repaint start one session without an error', (
    tester,
    service,
    clock,
    id,
    db,
  ) async {
    await tester.tap(find.text('Başlat'));
    await tester.tap(find.text('Başlat'));
    await tester.pumpAndSettle();
    expect(find.text('Durdur'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    final sessions = await db.select(db.sessions).get();
    expect(sessions.single.endedAt, isNull);
  }, size: const Size(400, 800));

  _driftTest('Clock rollback shows a SnackBar and leaves timer running', (
    tester,
    service,
    clock,
    id,
    db,
  ) async {
    await _tap(tester, find.text('Başlat'));
    clock.now = clock.now.subtract(const Duration(minutes: 1));
    await _tap(tester, find.text('Durdur'));
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Cihaz saati'),
      ),
      findsOneWidget,
    );
    expect((await db.select(db.sessions).getSingle()).endedAt, isNull);
  }, size: const Size(400, 800));
}
