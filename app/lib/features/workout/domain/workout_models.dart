/// 운동 기록 앱 모델 (계획 012). 기기 SQLite가 기준이고, 서버로는 묶음 동기화(011)로 보낸다.
library;

/// 기기 기록의 전송 상태
enum SyncState {
  /// 아직 서버가 받았다고 답하지 않음 (보낼 대상)
  pending('PENDING'),

  /// 서버가 APPLIED·IGNORED로 답함
  synced('SYNCED'),

  /// 서버가 값 오류 등으로 거절함. 다시 보내지 않고 기기 기록만 남긴다
  failed('FAILED');

  const SyncState(this.wire);

  final String wire;

  static SyncState fromWire(String wire) =>
      values.firstWhere((s) => s.wire == wire);
}

/// 종목 사전 한 항목 (GET /api/v1/exercises)
class ExerciseItem {
  const ExerciseItem({
    required this.id,
    required this.code,
    required this.nameKo,
    required this.bodyPart,
    required this.loadType,
    required this.defaultRestSec,
  });

  final int id;
  final String code;
  final String nameKo;
  final String bodyPart;
  final String loadType;
  final int defaultRestSec;
}

/// 기기에 저장된 운동 세션. 시각은 모두 UTC (마이크로초까지)
class LocalSession {
  const LocalSession({
    required this.clientId,
    required this.startedAt,
    this.endedAt,
    this.conditionNote,
    this.deleted = false,
    required this.clientUpdatedAt,
    this.syncState = SyncState.pending,
    this.failReason,
  });

  final String clientId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? conditionNote;
  final bool deleted;
  final DateTime clientUpdatedAt;
  final SyncState syncState;
  final String? failReason;
}

/// 기기에 저장된 세트. 무게·RPE는 소수 문자열("62.5")로 둬서 실수 오차를 피한다
class LocalSet {
  const LocalSet({
    required this.clientId,
    required this.sessionClientId,
    required this.exerciseId,
    required this.exerciseOrder,
    required this.setOrder,
    required this.weightKg,
    required this.reps,
    this.rpe,
    required this.completed,
    this.deleted = false,
    required this.performedAt,
    required this.clientUpdatedAt,
    this.syncState = SyncState.pending,
    this.failReason,
  });

  final String clientId;
  final String sessionClientId;
  final int exerciseId;
  final int exerciseOrder;
  final int setOrder;
  final String weightKg;
  final int reps;
  final String? rpe;
  final bool completed;
  final bool deleted;
  final DateTime performedAt;
  final DateTime clientUpdatedAt;
  final SyncState syncState;
  final String? failReason;
}

/// 새 세트 줄의 기본값 (FR-28). 값이 없으면 빈 칸
class SetDefaults {
  const SetDefaults({this.weightKg, this.reps});

  static const empty = SetDefaults();

  final String? weightKg;
  final int? reps;
}

/// 운동 완료 화면 요약. 완료되고 지우지 않은 세트만 센다
class SessionSummary {
  const SessionSummary({
    required this.setCount,
    required this.duration,
    required this.volumeKg,
  });

  final int setCount;
  final Duration duration;

  /// Σ 무게 × 횟수 (kg)
  final double volumeKg;
}

/// 한 번에 보낼 묶음. 세션을 세트보다 앞에 담는다
class PendingBatch {
  const PendingBatch({required this.sessions, required this.sets});

  final List<LocalSession> sessions;
  final List<LocalSet> sets;

  bool get isEmpty => sessions.isEmpty && sets.isEmpty;
  int get length => sessions.length + sets.length;
}

/// 묶음 동기화 결과의 항목 종류
enum SyncItemType {
  session('SESSION'),
  set('SET');

  const SyncItemType(this.wire);

  final String wire;
}

/// 묶음 동기화 결과 한 항목
class SyncItemResult {
  const SyncItemResult({
    required this.clientId,
    required this.type,
    required this.outcome,
    this.reason,
  });

  final String clientId;
  final SyncItemType type;

  /// APPLIED, IGNORED, FAILED
  final String outcome;

  /// FAILED일 때: INVALID_VALUE, UNKNOWN_EXERCISE, SESSION_NOT_FOUND
  final String? reason;
}
