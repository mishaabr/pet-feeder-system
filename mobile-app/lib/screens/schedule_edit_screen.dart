import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/feeding_schedule.dart';
import '../services/schedule_storage.dart';
import '../widgets/home_button.dart';
import 'guide_screen.dart';

class ScheduleEditScreenArguments {
  final FeedingSchedule? existingSchedule;
  final String baseUrl;

  ScheduleEditScreenArguments({
    this.existingSchedule,
    required this.baseUrl,
  });
}

class ScheduleEditScreen extends StatefulWidget {
  const ScheduleEditScreen({
    super.key,
    required this.baseUrl,
    this.existingSchedule,
  });

  static const routeName = '/schedule_edit';

  final String baseUrl;
  final FeedingSchedule? existingSchedule;

  @override
  State<ScheduleEditScreen> createState() => _ScheduleEditScreenState();
}

class _ScheduleEditScreenState extends State<ScheduleEditScreen> {
  final _nameController = TextEditingController();
  late FeedingSchedule _schedule;
  final _storage = ScheduleStorage();

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    if (widget.existingSchedule != null) {
      final src = widget.existingSchedule!;
      _schedule = FeedingSchedule(
        id: src.id,
        name: src.name,
        enabled: src.enabled,
        timesPerDay: {
          for (final d in Weekday.values)
            d: List<FeedingTime>.from(
              (src.timesPerDay[d] ?? [])
                  .map((t) => FeedingTime(
                        hour: t.hour,
                        minute: t.minute,
                        grams: t.grams,
                      )),
            ),
        },
      );
    } else {
      _schedule = _storage.createEmpty();
    }

    _nameController.text = _schedule.name;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickTime(Weekday day) async {
    final now = TimeOfDay.now();
    final result = await showTimePicker(
      context: context,
      initialTime: now,
    );

    if (result == null) return;

    final gramsStr = await _askForGrams();
    if (gramsStr == null) return;

    final grams = int.tryParse(gramsStr);
    if (grams == null || grams <= 0) {
      setState(() {
        _error = 'Podaj poprawną ilość karmy w gramach (> 0).';
      });
      return;
    }

    setState(() {
      _schedule.timesPerDay[day] ??= <FeedingTime>[];
      _schedule.timesPerDay[day]!.add(
        FeedingTime(
          hour: result.hour,
          minute: result.minute,
          grams: grams,
        ),
      );
      _schedule.timesPerDay[day]!.sort((a, b) {
        if (a.hour != b.hour) {
          return a.hour.compareTo(b.hour);
        }
        return a.minute.compareTo(b.minute);
      });
    });
  }

  Future<String?> _askForGrams() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ile gramów karmy?'),
        content: TextField(
          controller: controller,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: false),
          decoration: const InputDecoration(
            labelText: 'Gramy',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return result;
  }

  void _removeTime(Weekday day, int index) {
    setState(() {
      _schedule.timesPerDay[day]!.removeAt(index);
    });
  }

  void _copyMondayToAll() {
    final src = List<FeedingTime>.from(
      _schedule.timesPerDay[Weekday.mon] ?? [],
    );

    setState(() {
      for (final d in Weekday.values) {
        if (d == Weekday.mon) continue;
        _schedule.timesPerDay[d] = src
            .map((t) => FeedingTime(
                  hour: t.hour,
                  minute: t.minute,
                  grams: t.grams,
                ))
            .toList();
      }
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _error = 'Nazwa harmonogramu nie może być pusta.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final exists = await _storage.nameExists(
      name,
      exceptId: _schedule.id,
    );
    if (exists) {
      setState(() {
        _saving = false;
        _error =
            'Istnieje już harmonogram o takiej nazwie – podaj inną nazwę.';
      });
      return;
    }

    _schedule.name = name;
    await _storage.upsert(_schedule);

    final ok = await _syncScheduleToEsp32();
    if (!ok) {
      setState(() {
        _saving = false;
        _error =
            'Harmonogram zapisano lokalnie,\n'
            'ale nie udało się wysłać go do karmnika.\n'
            'Sprawdź połączenie Wi-Fi / adres karmnika.';
      });
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<bool> _syncScheduleToEsp32() async {
    final normalizedBase =
        widget.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uriSet = Uri.parse('$normalizedBase/schedule/set');
    final uriClear = Uri.parse('$normalizedBase/schedule/clear');

    final hasAnyTimes =
        _schedule.timesPerDay.values.any((list) => list.isNotEmpty);

    if (!_schedule.enabled || !hasAnyTimes) {
      try {
        final resp = await http.post(uriClear);
        if (resp.statusCode >= 200 && resp.statusCode < 300) return true;
        if (resp.statusCode == 404) return true;
      } catch (_) {
        return false;
      }
      return false;
    }

    final entries = <Map<String, dynamic>>[];
    _schedule.timesPerDay.forEach((weekday, times) {
      for (final t in times) {
        entries.add({
          'weekday': weekday.index,
          'hour': t.hour,
          'minute': t.minute,
          'grams': t.grams,
        });
      }
    });

    final payload = jsonEncode({
      'enabled': true,
      'entries': entries,
    });

    try {
      final resp = await http.post(
        uriSet,
        headers: {'Content-Type': 'application/json'},
        body: payload,
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) return true;
      if (resp.statusCode == 404) return true;
    } catch (_) {
      return false;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existingSchedule != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEdit ? 'Edytuj harmonogram' : 'Nowy harmonogram karmienia',
        ),
        actions: const [
          HomeButton(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nazwa harmonogramu',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                title: const Text('Harmonogram aktywny'),
                value: _schedule.enabled,
                onChanged: (v) {
                  setState(() {
                    _schedule.enabled = v;
                  });
                },
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: _copyMondayToAll,
                  child: const Text('Kopiuj rozkład z PN.'),
                ),
              ),
              const SizedBox(height: 12),
              const Divider(),
              ...Weekday.values.map(_buildDayCard).toList(),
              const SizedBox(height: 16),
              if (_error != null)
                Text(
                  _error!,
                  style:
                      const TextStyle(color: Colors.redAccent, fontSize: 13),
                ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Zapisz harmonogram'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  Navigator.of(context).pushNamed(GuideScreen.routeName);
                },
                child: const Text('Poradnik – zaproponuj harmonogram'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDayCard(Weekday day) {
    final times = _schedule.timesPerDay[day] ?? [];

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              weekdayToPlString(day),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (times.isEmpty)
              const Text(
                'Brak ustawionych karmień w tym dniu.',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              )
            else
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < times.length; i++)
                    Chip(
                      label: Text(times[i].format()),
                      onDeleted: () => _removeTime(day, i),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () => _pickTime(day),
                icon: const Icon(Icons.add),
                label: const Text('Dodaj karmienie'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
