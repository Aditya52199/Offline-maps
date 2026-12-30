import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Stores user supplied places for offline search. The app does not populate
/// this table with sample destinations; online search handles unknown places.
class DatabaseManager {
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final path = join(await getDatabasesPath(), 'offline_gps.db');
    _db = await openDatabase(
      path,
      version: 4,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE poi (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            latitude REAL NOT NULL,
            longitude REAL NOT NULL,
            category TEXT
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // Versions 1–3 contained only built-in demo destinations.
        if (oldVersion < 4) await db.delete('poi');
      },
    );
    return _db!;
  }

  Future<List<Map<String, dynamic>>> searchPois(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || kIsWeb) return const [];
    try {
      final db = await database;
      return await db.query(
        'poi',
        where: 'name LIKE ? OR category LIKE ?',
        whereArgs: ['%$trimmed%', '%$trimmed%'],
        limit: 8,
      );
    } catch (error) {
      debugPrint('Offline place search failed: $error');
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> getAllPois() async {
    if (kIsWeb) return const [];
    try {
      return await (await database).query('poi');
    } catch (error) {
      debugPrint('Could not load saved offline places: $error');
      return const [];
    }
  }
}
