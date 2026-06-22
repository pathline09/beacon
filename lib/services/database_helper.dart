import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path_utils;
import '../config/app_config.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = path_utils.join(dbPath, AppConfig.dbName);

    return await openDatabase(
      path,
      version: AppConfig.dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: _onConfigure,
    );
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS admins (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT UNIQUE NOT NULL,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS persons (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        id_number TEXT UNIQUE NOT NULL,
        face_image_path TEXT,
        face_feature_count INTEGER DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS attendance_projects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        mode INTEGER NOT NULL,
        server_url TEXT,
        description TEXT DEFAULT '',
        is_active INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS attendance_records (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_id INTEGER NOT NULL,
        person_name TEXT NOT NULL,
        person_id_number TEXT NOT NULL,
        checkin_time TEXT NOT NULL,
        mode INTEGER NOT NULL,
        synced INTEGER DEFAULT 0,
        FOREIGN KEY (project_id) REFERENCES attendance_projects(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS face_features (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        person_id_number TEXT NOT NULL,
        features TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (person_id_number) REFERENCES persons(id_number) ON DELETE CASCADE
      )
    ''');

    // 索引
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_persons_id_number ON persons(id_number)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_records_project ON attendance_records(project_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_records_person ON attendance_records(person_id_number)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_records_time ON attendance_records(checkin_time)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_features_person ON face_features(person_id_number)');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    final tables = [
      'face_features',
      'attendance_records',
      'attendance_projects',
      'persons',
      'admins',
    ];
    for (final t in tables) {
      await db.execute('DROP TABLE IF EXISTS $t');
    }
    await _onCreate(db, newVersion);
  }

  /// 关闭数据库（用于登出等场景）
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
