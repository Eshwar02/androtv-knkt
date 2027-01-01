import 'dart:async';

import 'package:flutter/material.dart';
import 'app_brand.dart';
import 'app_settings.dart';
import 'screens/splash_screen.dart';
import 'services/cast_media_picker.dart';
import 'ui/liquid_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();
  final sharedMedia = ValueNotifier<SharedCastMedia?>(null);
  unawaited(CastMediaPicker.listenForSharedMedia(
    (media) => sharedMedia.value = media,
  ));
  runApp(TvRemoteApp(settings: settings, sharedMedia: sharedMedia));
}

class TvRemoteApp extends StatelessWidget {
  const TvRemoteApp({required this.settings, this.sharedMedia, super.key});

  final AppSettings settings;
  final ValueNotifier<SharedCastMedia?>? sharedMedia;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return MaterialApp(
          title: appName,
          debugShowCheckedModeBanner: false,
          theme: _buildTheme(Brightness.light, settings.highContrast),
          darkTheme: _buildTheme(Brightness.dark, settings.highContrast),
          themeMode: settings.themeMode,
          home: SplashScreen(settings: settings, sharedMedia: sharedMedia),
        );
      },
    );
  }

  ThemeData _buildTheme(Brightness brightness, bool highContrast) {
    final ColorScheme colorScheme;
    if (highContrast) {
      colorScheme = brightness == Brightness.dark
          ? const ColorScheme.dark(
              primary: Colors.yellow,
              onPrimary: Colors.black,
              secondary: Colors.white,
              onSecondary: Colors.black,
              surface: Colors.black,
              onSurface: Colors.white,
              error: Color(0xFFFF6B6B),
              onError: Colors.black,
              outline: Colors.white,
            )
          : const ColorScheme.light(
              primary: Colors.black,
              onPrimary: Colors.white,
              secondary: Colors.black,
              onSecondary: Colors.white,
              surface: Colors.white,
              onSurface: Colors.black,
              error: Color(0xFF9B0000),
              onError: Colors.white,
              outline: Colors.black,
            );
    } else if (brightness == Brightness.dark) {
      colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF3789EC),
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFF9AC8FF),
        onPrimary: const Color(0xFF0D2A4D),
        primaryContainer: const Color(0xFF223D65),
        onPrimaryContainer: const Color(0xFFE8F1FF),
        secondary: const Color(0xFF91ABC6),
        onSecondary: const Color(0xFF2A1200),
        secondaryContainer: const Color(0xFF7C2D12),
        onSecondaryContainer: const Color(0xFFFFEDD5),
        surface: Colors.black,
        onSurface: const Color(0xFFFAFAFA),
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF0C0C0C),
        surfaceContainer: const Color(0xFF141414),
        surfaceContainerHigh: const Color(0xFF1C1C1C),
        surfaceContainerHighest: const Color(0xFF242424),
        onSurfaceVariant: const Color(0xFFBDBDBD),
        outline: const Color(0xFF8491A5),
        outlineVariant: const Color(0xFF414956),
        error: const Color(0xFFFF7A6B),
        onError: const Color(0xFF2A0500),
        errorContainer: const Color(0xFF7F1D1D),
        onErrorContainer: const Color(0xFFFFE4E0),
      );
    } else {
      colorScheme = ColorScheme.fromSeed(
        seedColor: const Color(0xFF3789EC),
        brightness: Brightness.light,
      ).copyWith(
        primary: const Color(0xFF1454B3),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFD8E7FF),
        onPrimaryContainer: const Color(0xFF133763),
        secondary: const Color(0xFF4D6682),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xFFFFE4D1),
        onSecondaryContainer: const Color(0xFF3A1700),
        surface: Colors.white,
        onSurface: const Color(0xFF151515),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFF8F8F8),
        surfaceContainer: const Color(0xFFF2F2F2),
        surfaceContainerHigh: const Color(0xFFECECEC),
        surfaceContainerHighest: const Color(0xFFE5E5E5),
        onSurfaceVariant: const Color(0xFF555555),
        outline: const Color(0xFF697587),
        outlineVariant: const Color(0xFFCAD2DE),
      );
    }

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      extensions: [LiquidGlassTheme(highContrast: highContrast)],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: colorScheme.onSurface,
        centerTitle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: TextStyle(color: colorScheme.onInverseSurface),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }
}
