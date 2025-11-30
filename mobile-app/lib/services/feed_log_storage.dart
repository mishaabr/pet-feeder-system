import 'package:sqflite/sqflite.dart';

import 'db_helper.dart';
import '../models/feed_log_entry.dart';
import '../models/feeding_schedule.dart';
import 'schedule_storage.dart';

enum FeedLogPeriod { day, week, month, year, all }

class FeedLogStorage {
  Future<Database> get _db async => DbHelper.instance.database;

  Future<void> addManual(int grams) async {
    final db = await _db;
    await db.insert('feed_log', {
      'schedule_id': null,
      'source': 'manual',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'grams': grams,
      'note': 'Ręczne wydanie karmy z aplikacji',
    });
  }

  Future<List<FeedLogEntry>> loadByPeriod(FeedLogPeriod period) async {
    final db = await _db;

    int? fromMs;

    final now = DateTime.now();
    switch (period) {
      case FeedLogPeriod.day:
        fromMs = DateTime(now.year, now.month, now.day)
            .millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.week:
        final monday = now.subtract(Duration(days: now.weekday - 1));
        fromMs = DateTime(monday.year, monday.month, monday.day)
            .millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.month:
        fromMs =
            DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.year:
        fromMs = DateTime(now.year, 1, 1).millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.all:
        fromMs = null;
        break;
    }

    List<Map<String, Object?>> rows;
    if (fromMs == null) {
      rows = await db.query(
        'feed_log',
        orderBy: 'timestamp DESC',
      );
    } else {
      rows = await db.query(
        'feed_log',
        where: 'timestamp >= ?',
        whereArgs: [fromMs],
        orderBy: 'timestamp DESC',
      );
    }

    return rows
        .map(
          (r) => FeedLogEntry(
            id: r['id'] as int,
            scheduleId: r['schedule_id'] as String?,
            source: r['source'] as String,
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              r['timestamp'] as int,
            ),
            grams: r['grams'] as int,
            note: r['note'] as String?,
          ),
        )
        .toList();
  }

  /// Uzupełnia w SQLite wpisy automatycznych karmień ("auto")
  /// na podstawie aktywnego harmonogramu i bieżącego czasu.
  /// Działa wstecz od ostatniego zapisanego karmienia auto (lub kilku dni wstecz).
  Future<void> backfillAutoFeeds() async {
    final db = await _db;

    // 1) Szukamy aktywnego harmonogramu
    final scheduleStorage = ScheduleStorage();
    final schedules = await scheduleStorage.loadAll();
    FeedingSchedule? active;
    for (final s in schedules) {
      if (s.enabled) {
        active = s;
        break;
      }
    }
    if (active == null) {
      // brak aktywnego harmonogramu – nie ma czego uzupełniać
      return;
    }

        // 2) Szukamy ostatniego karmienia auto w feed_log
    final lastRows = await db.rawQuery(
      "SELECT MAX(timestamp) AS ts FROM feed_log WHERE source = 'auto'",
    );

    int fromMs;
    if (lastRows.isNotEmpty && lastRows.first['ts'] != null) {
      fromMs = lastRows.first['ts'] as int;
    } else {
      // jeśli jeszcze nigdy nie było auto w logu – weźmy kilka dni wstecz,
      // ALE później i tak ograniczymy to datą utworzenia harmonogramu.
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 7));
      fromMs = start.millisecondsSinceEpoch;
    }

    //nie wcześniej niż data utworzenia aktywnego harmonogramu
    final scheduleRows = await db.query(
      'schedules',
      columns: ['created_at'],
      where: 'id = ?',
      whereArgs: [active.id],
      limit: 1,
    );

    if (scheduleRows.isNotEmpty && scheduleRows.first['created_at'] != null) {
      final createdMs = scheduleRows.first['created_at'] as int;
      if (fromMs < createdMs) {
        fromMs = createdMs;
      }
    }

    final from = DateTime.fromMillisecondsSinceEpoch(fromMs);
    final now = DateTime.now();

    // 3) Wczytujemy istniejące wpisy auto w oknie [from, now], żeby nie dublować
    final existingRows = await db.query(
      'feed_log',
      where: 'source = ? AND timestamp >= ? AND timestamp <= ?',
      whereArgs: ['auto', fromMs, now.millisecondsSinceEpoch],
    );

    final existingTimes = existingRows
        .map(
          (r) => DateTime.fromMillisecondsSinceEpoch(
            r['timestamp'] as int,
          ),
        )
        .toList();

    bool existsNear(DateTime t) {
      const toleranceMs = 5 * 60 * 1000; // ±5 minut
      for (final dt in existingTimes) {
        if ((dt.millisecondsSinceEpoch - t.millisecondsSinceEpoch).abs() <=
            toleranceMs) {
          return true;
        }
      }
      return false;
    }

    // 4) Iterujemy po dniach i godzinach z harmonogramu
    DateTime day = DateTime(from.year, from.month, from.day);
    final endDay = DateTime(now.year, now.month, now.day);

    while (!day.isAfter(endDay)) {
      // DateTime.weekday: pon=1..niedz=7
      final weekdayIndex = (day.weekday + 6) % 7; // 0=pon ... 6=niedz
      final weekday = weekdayFromIndex(weekdayIndex);

      final times = active.timesPerDay[weekday] ?? const <FeedingTime>[];

      for (final t in times) {
        final scheduled = DateTime(
          day.year,
          day.month,
          day.day,
          t.hour,
          t.minute,
        );

        if (scheduled.isAfter(from) && !scheduled.isAfter(now)) {
          if (!existsNear(scheduled)) {
            await db.insert('feed_log', {
              'schedule_id': active.id,
              'source': 'auto',
              'timestamp': scheduled.millisecondsSinceEpoch,
              'grams': t.grams,
              'note': 'Automatyczne karmienie wg harmonogramu',
            });

            // dodajemy też do listy istniejących, żeby nie powielić
            existingTimes.add(scheduled);
          }
        }
      }

      day = day.add(const Duration(days: 1));
    }
  }

  Future<Map<String, dynamic>> analytics(FeedLogPeriod period) async {
    final db = await _db;
    int? fromMs;
    final now = DateTime.now();

    switch (period) {
      case FeedLogPeriod.day:
        fromMs = DateTime(now.year, now.month, now.day)
            .millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.week:
        final monday = now.subtract(Duration(days: now.weekday - 1));
        fromMs = DateTime(monday.year, monday.month, monday.day)
            .millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.month:
        fromMs =
            DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.year:
        fromMs = DateTime(now.year, 1, 1).millisecondsSinceEpoch;
        break;
      case FeedLogPeriod.all:
        fromMs = null;
        break;
    }

    final where = fromMs == null ? null : 'timestamp >= ?';
    final whereArgs = fromMs == null ? null : [fromMs];

    final totalRow = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT SUM(grams) FROM feed_log'
      '${where == null ? '' : ' WHERE $where'}',
      whereArgs,
    ));

    final countRow = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM feed_log'
      '${where == null ? '' : ' WHERE $where'}',
      whereArgs,
    ));

    final totalGrams = totalRow ?? 0;
    final countFeedings = countRow ?? 0;

    // zakładamy, że znamy GRAMS_PER_SECOND z kalibracji
    const gramsPerSecond = 5.0;
    final totalSeconds = totalGrams / gramsPerSecond;

    return {
      'totalGrams': totalGrams,
      'countFeedings': countFeedings,
      'totalSeconds': totalSeconds,
    };
  }
}
