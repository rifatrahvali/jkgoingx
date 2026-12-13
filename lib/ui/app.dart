import 'package:material_ui/material_ui.dart';

import '../domain/clock.dart';
import '../domain/time_tracking_service.dart';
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
    return MaterialApp(
      title: 'JKGoingX',
      locale: const Locale('tr'),
      supportedLocales: const [Locale('tr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      highContrastTheme: _buildTheme(Brightness.light, highContrast: true),
      highContrastDarkTheme: _buildTheme(Brightness.dark, highContrast: true),
      home: HomeScreen(service: service, clock: clock),
    );
  }

  ThemeData _buildTheme(Brightness brightness, {bool highContrast = false}) {
    // Shared with the original SwiftUI TaskTheme.
    final dark = brightness == Brightness.dark;
    Color tone(int light, int night) => Color(dark ? night : light);
    final background = tone(0xFFFAF9F6, 0xFF0F0F0E);
    final panel = tone(0xFFFFFFFF, 0xFF161614);
    final ink = tone(0xFF111111, 0xFFF5F4F0);
    final accent = tone(0xFFB84A0E, 0xFFF59E0B);
    final divider = tone(0xFFE6E4DF, 0xFF262522);
    final pill = tone(0xFFEFECE8, 0xFF242320);
    final peach = tone(0xFFFFE4D1, 0xFF50321F);
    final colors = highContrast
        ? (dark
                  ? const ColorScheme.highContrastDark()
                  : const ColorScheme.highContrastLight())
              .copyWith(primary: accent)
        : ColorScheme.fromSeed(
            seedColor: const Color(0xFFFF9E5E),
            brightness: brightness,
          ).copyWith(
            surface: background,
            surfaceContainerLowest: panel,
            surfaceContainerLow: panel,
            surfaceContainer: panel,
            surfaceContainerHigh: pill,
            surfaceContainerHighest: dark ? const Color(0xFF47443F) : pill,
            onSurface: ink,
            onSurfaceVariant: tone(0xFF61605C, 0xFF8E8D88),
            outlineVariant: divider,
            primary: accent,
            primaryContainer: peach,
            onPrimaryContainer: ink,
            secondaryContainer: peach,
            onSecondaryContainer: ink,
            surfaceTint: Colors.transparent,
          );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: background,
      dividerColor: divider,
      dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? panel : background,
      ),
      dialogTheme: DialogThemeData(backgroundColor: dark ? panel : background),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
