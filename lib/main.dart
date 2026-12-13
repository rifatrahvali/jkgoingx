import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, debugPrint;
import 'package:jkgoingx/ui/live_activity.dart';
import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/ui/app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase.open(
    onWebResult: (result) {
      debugPrint(
        'JKGoingX web storage: ${result.chosenImplementation}, '
        'missing features: ${result.missingFeatures}',
      );
    },
  );
  final service = DriftTimeTrackingService(database);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    LiveActivitySync(
      applyLockCommands: service.applyPendingLockScreenCommands,
      loadCurrentTasks: () => service.watchAllTasks().first,
    ).start(service.watchAllTasks());
  }

  runApp(JkGoingXApp(service: service, clock: const SystemClock()));
}
