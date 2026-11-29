import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'config/app_config.dart';
import 'screens/splash_screen.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Saved API credentials, if the merchant has entered any.
  await AppConfig.instance.load();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(const MunimApp());
}

class MunimApp extends StatelessWidget {
  const MunimApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppConfig.instance),
        ChangeNotifierProvider(
          // Opening the database is async; the constructor has already
          // seeded an in-memory book so the first frame is never blank.
          create: (_) => AppState()..init(),
        ),
      ],
      child: MaterialApp(
        title: 'Paytm for Business',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: const SplashScreen(),
        builder: (context, child) {
          // Keep the phone-shaped layout readable on desktop and web, and
          // clamp text scaling so a device set to huge fonts cannot break
          // the dense money rows.
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(
                mq.textScaler.scale(1).clamp(0.85, 1.15),
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ClipRect(child: child ?? const SizedBox()),
              ),
            ),
          );
        },
      ),
    );
  }
}
