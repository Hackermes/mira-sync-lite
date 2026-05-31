import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/theme/app_theme.dart';
import 'presentation/splash/splash_screen.dart';
import 'features/settings/settings_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MiraSyncLiteApp()));
}

class MiraSyncLiteApp extends ConsumerWidget {
  const MiraSyncLiteApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch settingsProvider to dynamically trigger app-wide rebuilds when the accent theme color changes
    ref.watch(settingsProvider);
    final themeMode = ref.watch(themeModeProvider);
    
    return MaterialApp(
      title: 'Mira Sync',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: const SplashScreen(),
    );
  }
}
