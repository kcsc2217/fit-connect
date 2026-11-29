import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:trainer_ssaem/features/workout/data/workout_database.dart';

/// 테스트용 기기 DB. PC의 실제 SQLite(ffi)로 연다.
/// 같은 isolate에서 돌려야 위젯 테스트의 가짜 시간 안에서도 멈추지 않는다.
DatabaseFactory get testDbFactory {
  sqfliteFfiInit();
  return databaseFactoryFfiNoIsolate;
}

/// 테스트마다 새 메모리 DB
Future<Database> memoryWorkoutDb() =>
    openWorkoutDatabase(testDbFactory, inMemoryDatabasePath);

/// 기다리기 가짜. 바로 끝나고 기다리라고 한 시간만 기록한다
class FakeDelay {
  final waited = <Duration>[];

  Future<void> call(Duration duration) async => waited.add(duration);

  /// 기다린 시간을 초 단위로 (예: "2,2,4")
  String get seconds => waited.map((d) => d.inSeconds).join(',');
}
