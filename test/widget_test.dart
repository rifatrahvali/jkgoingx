import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/ui/app.dart';
import 'package:material_ui/material_ui.dart';

class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;

  @override
  DateTime nowUtc() => _now;

  void advance(Duration delta) {
    _now = _now.add(delta);
  }
}

void main() {
  testWidgets('Full stack smoke test: create task, start, advance, stop', (
    WidgetTester tester,
  ) async {
    final clock = _MutableClock(DateTime.utc(2026, 12, 12, 10, 0));
    final db = AppDatabase(NativeDatabase.memory());
    final service = DriftTimeTrackingService(db, clock: clock);

    await tester.pumpWidget(JkGoingXApp(service: service, clock: clock));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Neye vakit ayırıyorsun?'), findsOneWidget);

    await tester.tap(find.text('İlk görevini ekle'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Eskiz defteri');
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Eskiz defteri'), findsOneWidget);
    expect(find.text('0 dk'), findsWidgets);

    await tester.tap(find.text('Başlat'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Durdur'), findsOneWidget);

    clock.advance(const Duration(minutes: 15));
    await tester.tap(find.text('Durdur'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('15 dk'), findsWidgets);
    expect(find.text('15 dk eklendi · Toplam 15 dk'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    unawaited(service.dispose());
  });
}
