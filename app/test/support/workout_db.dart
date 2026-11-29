import 'dart:async';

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
  FakeDelay({this.hangFrom});

  /// 이 번째(0부터) 호출부터는 끝나지 않는다. 연결 실패가 계속될 때 재시도가 맴돌지 않게 멈춰 두는 용도
  final int? hangFrom;

  final waited = <Duration>[];

  Future<void> call(Duration duration) {
    waited.add(duration);
    final from = hangFrom;
    if (from != null && waited.length > from) return Completer<void>().future;
    return Future<void>.value();
  }

  /// 기다린 시간을 초 단위로 (예: "2,2,4")
  String get seconds => waited.map((d) => d.inSeconds).join(',');
}
