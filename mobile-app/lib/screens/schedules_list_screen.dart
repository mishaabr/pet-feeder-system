import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/feeding_schedule.dart';
import '../services/schedule_storage.dart';
import '../widgets/home_button.dart';
import 'schedule_edit_screen.dart';

class SchedulesListScreen extends StatefulWidget {
  const SchedulesListScreen({
    super.key,
    required this.baseUrl,
  });

  static const routeName = '/schedules';

  final String baseUrl;

  @override
  State<SchedulesListScreen> createState() => _SchedulesListScreenState();
}

class _SchedulesListScreenState extends State<SchedulesListScreen> {
  final _storage = ScheduleStorage();
  bool _loading = true;
  List<FeedingSchedule> _schedules = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final list = await _storage.loadAll();
    setState(() {
      _schedules = list;
      _loading = false;
    });
  }

  void _openEdit([FeedingSchedule? s]) {
    Navigator.of(context)
        .pushNamed(
      ScheduleEditScreen.routeName,
      arguments: ScheduleEditScreenArguments(
        existingSchedule: s,
        baseUrl: widget.baseUrl,
      ),
    )
        .then((_) {
      _reload();
    });
  }

  Future<void> _deleteSchedule(FeedingSchedule s) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usuń harmonogram'),
        content: Text(
          'Na pewno usunąć harmonogram "${s.name}"? Tej operacji nie da się cofnąć.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    if (s.enabled) {
      final normalizedBase =
          widget.baseUrl.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$normalizedBase/schedule/clear');
      try {
        await http.post(uri);
      } catch (_) {}
    }

    await _storage.delete(s.id);
    await _reload();
  }

  String _buildSummary(FeedingSchedule s) {
    int days = 0;
    int totalTimes = 0;
    s.timesPerDay.forEach((_, list) {
      if (list.isNotEmpty) {
        days++;
        totalTimes += list.length;
      }
    });
    return 'Aktywny: ${s.enabled ? "tak" : "nie"} • Dni z karmieniem: $days • Łącznie godzin: $totalTimes';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Harmonogramy karmienia'),
        actions: const [
          HomeButton(),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _schedules.isEmpty
                ? const Center(
                    child: Text(
                      'Brak zapisanych harmonogramów.\nKliknij +, żeby dodać nowy.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _schedules.length,
                    itemBuilder: (ctx, index) {
                      final s = _schedules[index];
                      return Card(
                        child: ListTile(
                          title: Text(s.name),
                          subtitle: Text(_buildSummary(s)),
                          onTap: () => _openEdit(s),
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) {
                              if (value == 'edit') {
                                _openEdit(s);
                              } else if (value == 'delete') {
                                _deleteSchedule(s);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('Edytuj'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Usuń'),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEdit(null),
        child: const Icon(Icons.add),
      ),
    );
  }
}
