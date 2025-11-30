// lib/screens/stats_home_screen.dart
import 'package:flutter/material.dart';
import '../widgets/home_button.dart';
import 'feed_history_screen.dart';
import 'analytics_screen.dart';

class StatsHomeScreen extends StatelessWidget {
  const StatsHomeScreen({super.key});

  static const routeName = '/stats';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Statystyki karmienia'),
        actions: const [HomeButton()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).pushNamed(
                        FeedHistoryScreen.routeName);
                  },
                  child: const Text('Historia karmień'),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonal(
                  onPressed: () {
                    Navigator.of(context).pushNamed(
                        AnalyticsScreen.routeName);
                  },
                  child: const Text('Analityka'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
