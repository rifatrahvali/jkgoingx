import 'package:material_ui/material_ui.dart';

import '../../domain/clock.dart';
import '../../domain/time_tracking_service.dart';
import 'screens/home_screen.dart';

/// Root Material 3 widget for JKGoingX.
class JkGoingXApp extends StatelessWidget {
  const JkGoingXApp({
    super.key,
    required this.service,
    this.clock = const SystemClock(),
  });

  final TimeTrackingService service;
  final Clock clock;

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF1A6B5C);

    return MaterialApp(
      title: 'JKGoingX',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: _buildTheme(Brightness.light, seedColor),
      darkTheme: _buildTheme(Brightness.dark, seedColor),
      home: HomeScreen(
        service: service,
        clock: clock,
      ),
    );
  }

  ThemeData _buildTheme(Brightness brightness, Color seedColor) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
