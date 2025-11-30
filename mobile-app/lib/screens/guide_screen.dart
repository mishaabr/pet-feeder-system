import 'package:flutter/material.dart';

import '../widgets/home_button.dart';
import '../models/feeding_schedule.dart';
import '../services/schedule_storage.dart';
import 'schedule_edit_screen.dart';

enum PetType { dog, cat }
enum BodyType { slim, normal, overweight }

class GuideScreen extends StatefulWidget {
  const GuideScreen({
    super.key,
    required this.baseUrl,
  });

  static const routeName = '/guide';

  final String baseUrl;

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  PetType _petType = PetType.dog;
  BodyType _bodyType = BodyType.normal;

  final _weightController = TextEditingController();
  final _ageController = TextEditingController();

  String? _resultText;

  @override
  void dispose() {
    _weightController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  void _calculate() async {
    final weight =
        double.tryParse(_weightController.text.replaceAll(',', '.'));
    final age =
        double.tryParse(_ageController.text.replaceAll(',', '.'));

    if (weight == null || weight <= 0 || age == null || age <= 0) {
      setState(() {
        _resultText =
            'Podaj poprawną wagę i wiek (większe od zera).';
      });
      return;
    }

    double baseKcal;
    if (_petType == PetType.dog) {
      baseKcal = 80 * weight;
    } else {
      baseKcal = 60 * weight;
    }

    switch (_bodyType) {
      case BodyType.slim:
        baseKcal *= 1.1;
        break;
      case BodyType.normal:
        break;
      case BodyType.overweight:
        baseKcal *= 0.9;
        break;
    }

    final gramsPerDay = baseKcal / 3.5;

    int mealsPerDay;
    if (age < 1) {
      mealsPerDay = 4;
    } else if (age < 7) {
      mealsPerDay = 2;
    } else {
      mealsPerDay = 3;
    }

    final gramsPerMeal = (gramsPerDay / mealsPerDay).round();

    final times = <FeedingTime>[];
    if (mealsPerDay == 2) {
      times.add(FeedingTime(hour: 8, minute: 0, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 20, minute: 0, grams: gramsPerMeal));
    } else if (mealsPerDay == 3) {
      times.add(FeedingTime(hour: 7, minute: 30, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 15, minute: 0, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 20, minute: 30, grams: gramsPerMeal));
    } else {
      times.add(FeedingTime(hour: 7, minute: 0, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 11, minute: 0, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 16, minute: 0, grams: gramsPerMeal));
      times.add(FeedingTime(hour: 20, minute: 0, grams: gramsPerMeal));
    }

    final storage = ScheduleStorage();
    final schedule = storage.createEmpty()
      ..enabled = false
      ..timesPerDay = {
        for (final d in Weekday.values) d: <FeedingTime>[],
      };

    for (final d in Weekday.values) {
      schedule.timesPerDay[d] = times
          .map((t) => FeedingTime(
                hour: t.hour,
                minute: t.minute,
                grams: t.grams,
              ))
          .toList();
    }

    setState(() {
      _resultText =
          'Na podstawie podanych danych zaproponowano harmonogram.\n'
          'Możesz go teraz dostosować i zapisać.';
    });

    if (!mounted) return;

    Navigator.of(context).pushNamed(
      ScheduleEditScreen.routeName,
      arguments: ScheduleEditScreenArguments(
        existingSchedule: schedule,
        baseUrl: widget.baseUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Poradnik karmienia'),
        actions: const [
          HomeButton(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text(
                'Wprowadź dane swojego zwierzaka.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: RadioListTile<PetType>(
                      title: const Text('Pies'),
                      value: PetType.dog,
                      groupValue: _petType,
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _petType = v);
                      },
                    ),
                  ),
                  Expanded(
                    child: RadioListTile<PetType>(
                      title: const Text('Kot'),
                      value: PetType.cat,
                      groupValue: _petType,
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _petType = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<BodyType>(
                value: _bodyType,
                items: const [
                  DropdownMenuItem(
                    value: BodyType.slim,
                    child: Text('Szczupła sylwetka'),
                  ),
                  DropdownMenuItem(
                    value: BodyType.normal,
                    child: Text('Normalna sylwetka'),
                  ),
                  DropdownMenuItem(
                    value: BodyType.overweight,
                    child: Text('Nadwaga'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _bodyType = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _weightController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Waga (kg)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ageController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Wiek (lata)',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _calculate,
                child: const Text('Zaproponuj harmonogram'),
              ),
              const SizedBox(height: 16),
              if (_resultText != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white10,
                  ),
                  child: Text(
                    _resultText!,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
