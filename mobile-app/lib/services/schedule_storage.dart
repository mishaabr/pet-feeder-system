// lib/services/schedule_storage.dart
import 'package:uuid/uuid.dart';
import 'package:sqflite/sqflite.dart';

import '../models/feeding_schedule.dart';
import 'db_helper.dart';

/// Magazyn harmonogramów oparty o SQLite.
/// Z zewnątrz używam nadal prostych metod: loadAll / upsert / delete / nameExists.
class ScheduleStorage {
  static const _uuid = Uuid();

  Future<Database> get _db async => DbHelper.instance.database;

  FeedingSchedule createEmpty() {
    return FeedingSchedule.empty(_uuid.v4());
  }

  Future<List<FeedingSchedule>> loadAll() async {
    final db = await _db;

    // pobieram najpierw wszystkie harmonogramy
    final schedulesRows = await db.query(
      'schedules',
      orderBy: 'created_at ASC',
    );

    // pobieram wszystkie czasy karmień
    final timesRows = await db.query('schedule_times');

    // grupuję czasy po schedule_id i weekday
    final timesBySchedule =
        <String, Map<Weekday, List<FeedingTime>>>{};

    for (final row in timesRows) {
      final sid = row['schedule_id'] as String;
      final weekdayIndex = row['weekday'] as int;
      final weekday = Weekday.values[weekdayIndex];

      final hour = row['hour'] as int;
      final minute = row['minute'] as int;
      final grams = row['grams'] as int;

      timesBySchedule.putIfAbsent(
        sid,
        () => {
          for (final d in Weekday.values) d: <FeedingTime>[],
        },
      );

      timesBySchedule[sid]![weekday]!.add(
            FeedingTime(
              hour: hour,
              minute: minute,
              grams: grams,
            ),
          );
    }

    final result = <FeedingSchedule>[];

    for (final row in schedulesRows) {
      final id = row['id'] as String;
      result.add(
        FeedingSchedule(
          id: id,
          name: row['name'] as String,
          enabled: (row['enabled'] as int) == 1,
          timesPerDay: timesBySchedule[id] ??
              {
                for (final d in Weekday.values) d: <FeedingTime>[],
              },
        ),
      );
    }

    return result;
  }

  /// Zapisuje (wstawia lub aktualizuje) harmonogram.
  /// Jeśli harmonogram jest włączony, wyłączam wszystkie inne (może być tylko jeden aktywny).
  Future<void> upsert(FeedingSchedule schedule) async {
    final db = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;

    // jeśli ten harmonogram ma być aktywny – wyłączam wszystkie inne
    if (schedule.enabled) {
      await db.update(
        'schedules',
        {'enabled': 0},
      );
    }

    // sprawdzam, czy już istnieje
    final existing = await db.query(
      'schedules',
      where: 'id = ?',
      whereArgs: [schedule.id],
      limit: 1,
    );

    if (existing.isEmpty) {
      await db.insert(
        'schedules',
        {
          'id': schedule.id,
          'name': schedule.name,
          'enabled': schedule.enabled ? 1 : 0,
          'created_at': now,
          'updated_at': now,
        },
      );
    } else {
      await db.update(
        'schedules',
        {
          'name': schedule.name,
          'enabled': schedule.enabled ? 1 : 0,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [schedule.id],
      );

      // usuwam stare wpisy z times, bo zaraz wstawimy komplet od zera
      await db.delete(
        'schedule_times',
        where: 'schedule_id = ?',
        whereArgs: [schedule.id],
      );
    }

    // wstawiam wszystkie czasy karmień
    for (final entry in schedule.timesPerDay.entries) {
      final weekday = entry.key.index;
      for (final time in entry.value) {
        await db.insert(
          'schedule_times',
          {
            'schedule_id': schedule.id,
            'weekday': weekday,
            'hour': time.hour,
            'minute': time.minute,
            'grams': time.grams,
          },
        );
      }
    }
  }

  Future<void> delete(String id) async {
    final db = await _db;
    await db.delete(
      'schedules',
      where: 'id = ?',
      whereArgs: [id],
    );
    // dzięki ON DELETE CASCADE w definicji tabeli schedule_times
    // powiązane rekordy zostaną automatycznie usunięte
  }

  /// Sprawdza, czy istnieje harmonogram o takiej nazwie (case-insensitive).
  /// exceptId – używam przy edycji, żeby nie porównywać z samym sobą.
  Future<bool> nameExists(String name, {String? exceptId}) async {
    final db = await _db;
    final rows = await db.query(
      'schedules',
      where: exceptId == null
          ? 'LOWER(name) = ?'
          : 'LOWER(name) = ? AND id != ?',
      whereArgs: exceptId == null
          ? [name.toLowerCase()]
          : [name.toLowerCase(), exceptId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }
}
