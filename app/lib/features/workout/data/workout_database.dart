import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

/// 기기 운동 기록 DB 스키마 버전. 바꾸면 올리고 onUpgrade를 더한다
const workoutDbVersion = 1;

/// 기기 운동 기록 DB를 연다. 앱은 sqflite, 테스트는 sqflite_common_ffi의 factory를 넘긴다.
/// 시각은 UTC 마이크로초 정수 (서버 DATETIME(6)과 같은 정밀도), 무게·RPE는 소수 문자열.
Future<Database> openWorkoutDatabase(DatabaseFactory factory, String path) =>
    factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: workoutDbVersion,
        singleInstance: false,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _create,
      ),
    );

Future<void> _create(Database db, int version) async {
  final batch = db.batch()
    // owner_user_id: 기기 기록의 주인. 다른 회원이 로그인하면 기록을 지운다
    ..execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)')
    ..execute('''
      CREATE TABLE exercises (
        id INTEGER PRIMARY KEY,
        code TEXT NOT NULL,
        name_ko TEXT NOT NULL,
        body_part TEXT NOT NULL,
        load_type TEXT NOT NULL,
        default_rest_sec INTEGER NOT NULL
      )''')
    ..execute('''
      CREATE TABLE sessions (
        client_id TEXT PRIMARY KEY,
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        condition_note TEXT,
        deleted INTEGER NOT NULL DEFAULT 0,
        client_updated_at INTEGER NOT NULL,
        sync_state TEXT NOT NULL,
        fail_reason TEXT
      )''')
    ..execute('''
      CREATE TABLE sets (
        client_id TEXT PRIMARY KEY,
        session_client_id TEXT NOT NULL REFERENCES sessions (client_id),
        exercise_id INTEGER NOT NULL,
        exercise_order INTEGER NOT NULL,
        set_order INTEGER NOT NULL,
        weight_kg TEXT NOT NULL,
        reps INTEGER NOT NULL,
        rpe TEXT,
        completed INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        performed_at INTEGER NOT NULL,
        client_updated_at INTEGER NOT NULL,
        sync_state TEXT NOT NULL,
        fail_reason TEXT
      )''')
    ..execute('CREATE INDEX idx_sets_session ON sets (session_client_id)')
    // 지난 기록 기본값 (FR-28)
    ..execute(
      'CREATE INDEX idx_sets_exercise ON sets (exercise_id, performed_at)',
    )
    ..execute('CREATE INDEX idx_sets_sync ON sets (sync_state)')
    ..execute('CREATE INDEX idx_sessions_sync ON sessions (sync_state)');
  await batch.commit(noResult: true);
}

/// 기기 운동 기록 DB. 처음 읽을 때 연다. 테스트는 메모리 DB로 바꿔 끼운다
final workoutDatabaseProvider = Provider<Future<Database>>((ref) async {
  final dir = await getDatabasesPath();
  return openWorkoutDatabase(databaseFactory, '$dir/workout.db');
});
