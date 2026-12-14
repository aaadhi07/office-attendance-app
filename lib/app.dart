import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'presentation/screens/home_shell.dart';
import 'presentation/screens/splash_screen.dart';

class RebsHrmsApp extends StatelessWidget {
  const RebsHrmsApp({super.key, this.showSplash = false});

  final bool showSplash;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'REBS HRMS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: showSplash ? const SplashScreen() : const HomeShell(),
    );
  }
}
