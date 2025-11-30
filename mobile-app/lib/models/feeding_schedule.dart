// lib/models/feeding_schedule.dart
import 'dart:convert';

/// Dni tygodnia w prostym enumie.
/// Zakładam, że poniedziałek = 0 itd.
enum Weekday { mon, tue, wed, thu, fri, sat, sun }

Weekday weekdayFromIndex(int idx) => Weekday.values[idx];

String weekdayToPlString(Weekday d) {
  switch (d) {
    case Weekday.mon:
      return 'Poniedziałek';
    case Weekday.tue:
      return 'Wtorek';
    case Weekday.wed:
      return 'Środa';
    case Weekday.thu:
      return 'Czwartek';
    case Weekday.fri:
      return 'Piątek';
    case Weekday.sat:
      return 'Sobota';
    case Weekday.sun:
      return 'Niedziela';
  }
}

/// Prosta struktura pojedynczej godziny karmienia.
class FeedingTime {
  int hour;   // 0–23
  int minute; // 0–59
  int grams;  // ilość karmy w gramach

  FeedingTime({
    required this.hour,
    required this.minute,
    required this.grams,
  });

  factory FeedingTime.fromJson(Map<String, dynamic> json) {
    return FeedingTime(
      hour: json['hour'] as int,
      minute: json['minute'] as int,
      grams: json['grams'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'hour': hour,
        'minute': minute,
        'grams': grams,
      };

  String format() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}'
      ' (${grams} g)';
}


/// Model całego harmonogramu.
/// Na potrzeby pracy – lokalne przechowywanie w SharedPreferences.
class FeedingSchedule {
  String id; // np. uuid,
  String name;
  bool enabled;

  /// Mapowanie: dzień tygodnia -> lista godzin karmienia.
  Map<Weekday, List<FeedingTime>> timesPerDay;

  FeedingSchedule({
    required this.id,
    required this.name,
    required this.enabled,
    required this.timesPerDay,
  });

  factory FeedingSchedule.empty(String id) {
    return FeedingSchedule(
      id: id,
      name: '',
      enabled: true,
      timesPerDay: {
        for (final d in Weekday.values) d: <FeedingTime>[],
      },
    );
  }

  factory FeedingSchedule.fromJson(Map<String, dynamic> json) {
    final map = <Weekday, List<FeedingTime>>{};
    final raw = json['timesPerDay'] as Map<String, dynamic>;
    raw.forEach((key, value) {
      final idx = int.parse(key);
      final list = (value as List)
          .map((e) => FeedingTime.fromJson(e as Map<String, dynamic>))
          .toList();
      map[weekdayFromIndex(idx)] = list;
    });

    return FeedingSchedule(
      id: json['id'] as String,
      name: json['name'] as String,
      enabled: json['enabled'] as bool,
      timesPerDay: map,
    );
  }

  Map<String, dynamic> toJson() {
    final raw = <String, dynamic>{};
    timesPerDay.forEach((weekday, list) {
      raw[weekday.index.toString()] =
          list.map((t) => t.toJson()).toList();
    });

    return {
      'id': id,
      'name': name,
      'enabled': enabled,
      'timesPerDay': raw,
    };
  }

  static List<FeedingSchedule> listFromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr) as List<dynamic>;
    return decoded
        .map((e) => FeedingSchedule.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static String listToJsonString(List<FeedingSchedule> list) {
    final encoded = list.map((s) => s.toJson()).toList();
    return jsonEncode(encoded);
  }
}
