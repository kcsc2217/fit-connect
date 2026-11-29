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

  @override
  bool offline = false;

  @override
  Stream<bool> get offlineChanges => const Stream.empty();
}

/// 종목 사전 픽스처 (기록 화면 테스트)
const bench = ExerciseItem(
  id: 1,
  code: 'BENCH_PRESS',
  nameKo: '벤치프레스',
  bodyPart: 'CHEST',
  loadType: 'BARBELL',
  defaultRestSec: 90,
);
const pushUp = ExerciseItem(
  id: 2,
  code: 'PUSH_UP',
  nameKo: '푸시업',
  bodyPart: 'CHEST',
  loadType: 'BODYWEIGHT',
  defaultRestSec: 60,
);
const squat = ExerciseItem(
  id: 3,
  code: 'BACK_SQUAT',
  nameKo: '백 스쿼트',
  bodyPart: 'LEGS',
  loadType: 'BARBELL',
  defaultRestSec: 120,
);
const allExercises = [bench, pushUp, squat];

/// 서버 종목 사전 응답 본문
List<Map<String, Object?>> exercisesJson([
  List<ExerciseItem> items = allExercises,
]) => [
  for (final e in items)
    {
      'id': e.id,
      'code': e.code,
      'nameKo': e.nameKo,
      'bodyPart': e.bodyPart,
      'loadType': e.loadType,
      'defaultRestSec': e.defaultRestSec,
    },
];

/// 테스트가 앞으로 돌릴 수 있는 시계 (휴식 타이머)
class MutableClock {
  MutableClock(this.now);

  DateTime now;

  DateTime call() => now;

  void advance(Duration d) => now = now.add(d);
}

/// 테스트 데이터 변형
extension LocalSessionTestCopy on LocalSession {
  /// 끝난 세션으로
  LocalSession copyEnded(DateTime endedAt) => LocalSession(
    clientId: clientId,
    startedAt: startedAt,
    endedAt: endedAt,
    deleted: deleted,
    clientUpdatedAt: clientUpdatedAt,
    syncState: syncState,
  );
}

extension LocalSetTestCopy on LocalSet {
  /// 세션 안 종목 순서를 바꾼다
  LocalSet withExerciseOrder(int order) => LocalSet(
    clientId: clientId,
    sessionClientId: sessionClientId,
    exerciseId: exerciseId,
    exerciseOrder: order,
    setOrder: setOrder,
    weightKg: weightKg,
    reps: reps,
    rpe: rpe,
    completed: completed,
    deleted: deleted,
    performedAt: performedAt,
    clientUpdatedAt: clientUpdatedAt,
    syncState: syncState,
  );
}
