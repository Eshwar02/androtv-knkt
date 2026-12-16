import 'package:flutter/material.dart';
import 'app_settings.dart';
import 'screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await AppSettings.load();
  runApp(TvRemoteApp(settings: settings));
}

class TvRemoteApp extends StatelessWidget {
  const TvRemoteApp({required this.settings, super.key});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return MaterialApp(
          title: 'TV Remote',
          debugShowCheckedModeBanner: false,
          theme: _buildTheme(Brightness.light, settings.highContrast),
          darkTheme: _buildTheme(Brightness.dark, settings.highContrast),
          themeMode: settings.themeMode,
          home: SplashScreen(settings: settings),
        );
      },
    );
  }

  ThemeData _buildTheme(Brightness brightness, bool highContrast) {
    final colorScheme = highContrast
        ? brightness == Brightness.dark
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
              )
        : ColorScheme.fromSeed(
            seedColor: const Color(0xFF137C73),
            brightness: brightness,
          );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        centerTitle: false,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }
}