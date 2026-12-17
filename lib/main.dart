import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const MetaBoomApp());
}

class MetaBoomApp extends StatelessWidget {
  const MetaBoomApp({super.key});

  static const Color primaryRed = Color(0xFFFF1600);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MetaBoom',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'SpaceGrotesk',
        scaffoldBackgroundColor: const Color(0xFF050507),
        colorScheme: const ColorScheme.dark(
          primary: primaryRed,
          secondary: Color(0xFF00FF41),
          surface: Color(0xFF0D0F13),
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}
