import 'package:jkgoingx/data/app_database.dart';
import 'package:jkgoingx/data/drift_time_tracking_service.dart';
import 'package:jkgoingx/domain/clock.dart';
import 'package:jkgoingx/ui/app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final database = AppDatabase.open();
  final service = DriftTimeTrackingService(database);

  runApp(
    JkGoingXApp(
      service: service,
      clock: const SystemClock(),
    ),
  );
}
