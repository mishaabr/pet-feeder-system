// lib/main.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/home_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/manual_feed_screen.dart';
import 'screens/schedules_list_screen.dart';
import 'screens/schedule_edit_screen.dart';
import 'screens/guide_screen.dart';
import 'screens/stats_home_screen.dart';
import 'screens/feed_history_screen.dart';
import 'screens/analytics_screen.dart';
import 'models/feeding_schedule.dart';
import 'services/feed_log_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FeederRootApp());
}

/// Główny widget aplikacji.
class FeederRootApp extends StatefulWidget {
  const FeederRootApp({super.key});

  @override
  State<FeederRootApp> createState() => _FeederRootAppState();
}

class _FeederRootAppState extends State<FeederRootApp> {
  static const _prefsKeyBaseUrl = 'feeder_base_url';

  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  String _feederBaseUrl = 'http://feeder.local';
  bool _loading = true;
  Timer? _autoBackfillTimer;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _autoBackfillTimer?.cancel();
    super.dispose();
  }


  Future<void> _loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKeyBaseUrl);

    final feedStorage = FeedLogStorage();
    // pierwszy backfill przy starcie
    await feedStorage.backfillAutoFeeds();

    // ДОБАВЛЯЕМ: периодический backfill, пока aplikacja działa
    _autoBackfillTimer?.cancel();
    _autoBackfillTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) async {
        await feedStorage.backfillAutoFeeds();
      },
    );

    setState(() {
      _feederBaseUrl = stored ?? 'http://feeder.local';
      _loading = false;
    });
  }



  Future<void> _saveBaseUrl(String baseUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeyBaseUrl, baseUrl);
    setState(() {
      _feederBaseUrl = baseUrl;
    });
  }

  Future<void> _openSetup() async {
    final newBaseUrl = await _navKey.currentState!.push<String>(
      MaterialPageRoute(
        builder: (_) =>
            SetupScreen(initialFeederBaseUrl: _feederBaseUrl),
      ),
    );

    if (newBaseUrl != null && newBaseUrl.isNotEmpty) {
      await _saveBaseUrl(newBaseUrl.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ESP32 Feeder',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navKey,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: _loading
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : HomeScreen(
              baseUrl: _feederBaseUrl,
              onChangeBaseUrl: _saveBaseUrl,
              onOpenSetup: _openSetup,
            ),
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case HomeScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => HomeScreen(
                baseUrl: _feederBaseUrl,
                onChangeBaseUrl: _saveBaseUrl,
                onOpenSetup: _openSetup,
              ),
            );

          case ManualFeedScreen.routeName:
            final arg = settings.arguments;
            final baseUrl =
                (arg is String && arg.isNotEmpty) ? arg : _feederBaseUrl;
            return MaterialPageRoute(
              builder: (_) => ManualFeedScreen(baseUrl: baseUrl),
            );

          case SchedulesListScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => SchedulesListScreen(
                baseUrl: _feederBaseUrl,
              ),
            );

          case ScheduleEditScreen.routeName:
            final args =
                settings.arguments as ScheduleEditScreenArguments?;
            final baseUrl = args?.baseUrl ?? _feederBaseUrl;
            return MaterialPageRoute(
              builder: (_) => ScheduleEditScreen(
                baseUrl: baseUrl,
                existingSchedule: args?.existingSchedule,
              ),
            );

          case GuideScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => GuideScreen(
                baseUrl: _feederBaseUrl,
              ),
            );

          case StatsHomeScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => const StatsHomeScreen(),
            );

          case FeedHistoryScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => const FeedHistoryScreen(),
            );

          case AnalyticsScreen.routeName:
            return MaterialPageRoute(
              builder: (_) => const AnalyticsScreen(),
            );
        }
        return null;
      },
    );
  }
}
