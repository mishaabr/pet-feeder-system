// lib/screens/feed_history_screen.dart
import 'package:flutter/material.dart';
import '../models/feed_log_entry.dart';
import '../services/feed_log_storage.dart';
import '../widgets/home_button.dart';

class FeedHistoryScreen extends StatefulWidget {
  const FeedHistoryScreen({super.key});

  static const routeName = '/feed_history';

  @override
  State<FeedHistoryScreen> createState() => _FeedHistoryScreenState();
}

class _FeedHistoryScreenState extends State<FeedHistoryScreen> {
  final _storage = FeedLogStorage();
  FeedLogPeriod _period = FeedLogPeriod.week;

  bool _loading = true;
  List<FeedLogEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final data = await _storage.loadByPeriod(_period);
    setState(() {
      _entries = data;
      _loading = false;
    });
  }

  String _periodLabel(FeedLogPeriod p) {
    switch (p) {
      case FeedLogPeriod.day:
        return 'Dzień';
      case FeedLogPeriod.week:
        return 'Tydzień';
      case FeedLogPeriod.month:
        return 'Miesiąc';
      case FeedLogPeriod.year:
        return 'Rok';
      case FeedLogPeriod.all:
        return 'Cały okres';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historia karmień'),
        actions: const [HomeButton()],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButtonFormField<FeedLogPeriod>(
                value: _period,
                decoration: const InputDecoration(
                  labelText: 'Zakres czasu',
                ),
                items: FeedLogPeriod.values
                    .map((p) => DropdownMenuItem(
                          value: p,
                          child: Text(_periodLabel(p)),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _period = v);
                  _load();
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(),
                    )
                  : ListView.builder(
                      itemCount: _entries.length,
                      itemBuilder: (ctx, i) {
                        final e = _entries[i];
                        final ts = e.timestamp;
                        final dateStr =
                            '${ts.year.toString().padLeft(4, '0')}-'
                            '${ts.month.toString().padLeft(2, '0')}-'
                            '${ts.day.toString().padLeft(2, '0')} '
                            '${ts.hour.toString().padLeft(2, '0')}:'
                            '${ts.minute.toString().padLeft(2, '0')}';

                        return ListTile(
                          title: Text('$dateStr – ${e.grams} g'),
                          subtitle: Text('Źródło: ${e.source}'),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
