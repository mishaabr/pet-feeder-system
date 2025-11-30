// lib/services/db_helper.dart
import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Bardzo prosty singleton do obsługi bazy SQLite.
/// Odpowiada za otwarcie pliku .db i utworzenie tabel przy pierwszym starcie.
class DbHelper {
  DbHelper._internal();
  static final DbHelper instance = DbHelper._internal();

  static const _dbName = 'feeder.db';
  static const _dbVersion = 1;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, _dbName);

    return openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
    );
  }

  FutureOr<void> _onCreate(Database db, int version) async {
    // Uwaga: tutaj używam typów SQLite (INTEGER/TEXT), nie dokładnie jak w diagramie,
    // ale logika jest taka sama.

    // Tabela harmonogramów
    await db.execute('''
      CREATE TABLE schedules (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        enabled INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    // Tabela z pojedynczymi karmieniami w ramach harmonogramu
    await db.execute('''
      CREATE TABLE schedule_times (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        schedule_id TEXT NOT NULL,
        weekday INTEGER NOT NULL,
        hour INTEGER NOT NULL,
        minute INTEGER NOT NULL,
        grams INTEGER NOT NULL,
        FOREIGN KEY (schedule_id) REFERENCES schedules(id) ON DELETE CASCADE
      );
    ''');

    // Historia karmień – na razie tylko struktura, użyjemy później do statystyk
    await db.execute('''
      CREATE TABLE feed_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        schedule_id TEXT,
        source TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        grams INTEGER NOT NULL,
        note TEXT,
        FOREIGN KEY (schedule_id) REFERENCES schedules(id)
      );
    ''');
  }
}
