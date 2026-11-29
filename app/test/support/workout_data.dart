import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 기본 시각: 2026-11-24 12:00 UTC (한국 21:00)
final t0 = DateTime.utc(2026, 11, 24, 12);

/// 기기에 바로 넣을 세션 (전송 엔진 테스트는 기록기를 거치지 않고 저장소에 직접 넣는다)
LocalSession session(
  String clientId, {
  DateTime? startedAt,
  DateTime? updatedAt,
  bool deleted = false,
  SyncState syncState = SyncState.pending,
}) => LocalSession(
  clientId: clientId,
  startedAt: startedAt ?? t0,
  deleted: deleted,
  clientUpdatedAt: updatedAt ?? startedAt ?? t0,
  syncState: syncState,
);

/// 기기에 바로 넣을 세트
LocalSet set(
  String clientId,
  String sessionClientId, {
  int exerciseId = 1,
  int setOrder = 0,
  String weightKg = '60',
  int reps = 10,
  bool completed = true,
  bool deleted = false,
  DateTime? performedAt,
  DateTime? updatedAt,
  SyncState syncState = SyncState.pending,
}) => LocalSet(
  clientId: clientId,
  sessionClientId: sessionClientId,
  exerciseId: exerciseId,
  exerciseOrder: 0,
  setOrder: setOrder,
  weightKg: weightKg,
  reps: reps,
  completed: completed,
  deleted: deleted,
  performedAt: performedAt ?? t0,
  clientUpdatedAt: updatedAt ?? performedAt ?? t0,
  syncState: syncState,
);

/// 전송 예약 횟수만 세는 전송 엔진 (기록기·앱 생명주기 테스트용)
class CountingSyncEngine implements SyncEngine {
  int scheduled = 0;

  @override
  void schedule() => scheduled++;

  @override
  Future<void> get idle async {}
}
