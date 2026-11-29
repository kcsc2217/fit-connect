import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/core/time/clock.dart';
import 'package:trainer_ssaem/features/auth/data/current_user.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/set_input.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:uuid/uuid.dart';

/// 운동 기록 (013 화면이 부른다). 모든 변경은 기기에 먼저 "전송 대기"로 쓰고 전송을 예약한다.
/// 수정 시각(client_updated_at)은 항상 이전 값보다 커지게 한다: 서버는 더 새로운 값만 받으므로(last-write-wins)
/// 같은 마이크로초에 두 번 고치면 뒤의 수정이 서버에서 무시될 수 있다.
class WorkoutRecorder {
  WorkoutRecorder({
    required this._store,
    required this._engine,
    required this._clock,
    required this._currentUserId,
    String Function()? newId,
  }) : _newId = newId ?? const Uuid().v4;

  final WorkoutStore _store;
  final SyncEngine _engine;
  final DateTime Function() _clock;
  final Future<int?> Function() _currentUserId;
  final String Function() _newId;

  /// 쓰기를 하나씩 차례로 한다. 같은 세트를 기다리지 않고 두 번 고치면 둘 다 같은 행을 읽고
  /// 뒤의 저장이 앞의 변경을 덮어쓰기 때문이다 (리뷰 5)
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// 자유 기록으로 운동을 시작한다. 기기 기록의 주인을 지금 회원으로 정한다 (다른 회원 기록이면 지움)
  Future<LocalSession> startSession() => _serial(() async {
    final userId = await _currentUserId();
    if (userId != null) await _store.claimOwner(userId);
    final now = _now();
    final session = LocalSession(
      clientId: _newId(),
      startedAt: now,
      clientUpdatedAt: now,
    );
    await _store.saveSession(session);
    _engine.schedule();
    return session;
  });

  /// 새 세트 줄의 기본값 (FR-28): 같은 세션의 앞 세트 → 그 종목의 지난 기록 → 빈 값
  Future<SetDefaults> defaultsFor(
    String sessionClientId,
    int exerciseId,
  ) async {
    final last =
        await _store.lastSetInSession(sessionClientId, exerciseId) ??
        await _store.lastSetOfExercise(
          exerciseId,
          excludeSessionClientId: sessionClientId,
        );
    return last == null
        ? SetDefaults.empty
        : SetDefaults(weightKg: last.weightKg, reps: last.reps);
  }

  /// 세트를 추가한다. 무게·RPE는 소수 문자열 ("62.5").
  /// 형식이 틀리면 저장하지 않고 ArgumentError로 실패한 Future를 돌려준다 (화면이 먼저 막는다. 서버로 못 보낼 값이 기기에 쌓이지 않게)
  Future<LocalSet> addSet({
    required String sessionClientId,
    required int exerciseId,
    required int exerciseOrder,
    required int setOrder,
    required String weightKg,
    required int reps,
    String? rpe,
    bool completed = false,
  }) async {
    _checkSet(weightKg: weightKg, reps: reps, rpe: rpe);
    return _serial(() async {
      final now = _now();
      final set = LocalSet(
        clientId: _newId(),
        sessionClientId: sessionClientId,
        exerciseId: exerciseId,
        exerciseOrder: exerciseOrder,
        setOrder: setOrder,
        weightKg: weightKg,
        reps: reps,
        rpe: rpe,
        completed: completed,
        performedAt: now,
        clientUpdatedAt: now,
      );
      await _store.saveSet(set);
      _engine.schedule();
      return set;
    });
  }

  /// 세트를 고친다 (무게·횟수·RPE·완료 체크). 완료로 바꾸면 수행 시각을 지금으로.
  /// RPE를 비우려면 [clearRpe] (null은 "바꾸지 않음"이라서)
  Future<LocalSet> updateSet(
    String clientId, {
    String? weightKg,
    int? reps,
    String? rpe,
    bool clearRpe = false,
    bool? completed,
  }) async {
    _checkSet(weightKg: weightKg, reps: reps, rpe: rpe);
    return _changeSet(clientId, (s, updatedAt) {
      final nowCompleted = completed ?? s.completed;
      return _copySet(
        s,
        weightKg: weightKg ?? s.weightKg,
        reps: reps ?? s.reps,
        rpe: rpe ?? s.rpe,
        clearRpe: clearRpe,
        completed: nowCompleted,
        performedAt: nowCompleted && !s.completed ? updatedAt : s.performedAt,
        clientUpdatedAt: updatedAt,
      );
    });
  }

  /// 세트를 지운다. 행은 남기고 삭제 표시를 보낸다 (tombstone)
  Future<void> deleteSet(String clientId) => _changeSet(
    clientId,
    (s, updatedAt) => _copySet(s, deleted: true, clientUpdatedAt: updatedAt),
  );

  /// 마지막 기록에서 이만큼 지나면 끝내지 않은 운동을 자동으로 마친다 (013 리뷰 7).
  /// 며칠 전 운동에 오늘 세트가 쌓이고 운동 시간이 수천 분으로 나오는 것을 막는다
  static const staleAfter = Duration(hours: 12);

  /// 마지막 기록이 [staleAfter]보다 오래된 운동을 그 마지막 기록 시각으로 마친다. 마친 개수
  Future<int> closeStaleSessions() => _serial(() async {
    final stale = await _store.staleOpenSessions(_now().subtract(staleAfter));
    for (final (s, lastActivity) in stale) {
      await _store.saveSession(
        LocalSession(
          clientId: s.clientId,
          startedAt: s.startedAt,
          endedAt: lastActivity,
          conditionNote: s.conditionNote,
          deleted: s.deleted,
          clientUpdatedAt: _nextUpdatedAt(s.clientUpdatedAt),
        ),
      );
    }
    if (stale.isNotEmpty) _engine.schedule();
    return stale.length;
  });

  /// 운동을 마친다 (종료 시각 저장)
  Future<LocalSession> finishSession(
    String clientId, {
    String? conditionNote,
  }) => _serial(() async {
    final s = await _store.findSession(clientId);
    if (s == null) throw StateError('기기에 없는 세션: $clientId');
    final updatedAt = _nextUpdatedAt(s.clientUpdatedAt);
    final finished = LocalSession(
      clientId: s.clientId,
      startedAt: s.startedAt,
      endedAt: _now(),
      conditionNote: conditionNote ?? s.conditionNote,
      deleted: s.deleted,
      clientUpdatedAt: updatedAt,
    );
    await _store.saveSession(finished);
    _engine.schedule();
    return finished;
  });

  /// 완료 화면 요약: 완료되고 지우지 않은 세트만. 볼륨 = Σ 무게 × 횟수
  Future<SessionSummary> summary(String sessionClientId) async {
    final session = await _store.findSession(sessionClientId);
    final done = (await _store.setsOfSession(sessionClientId))
        .where((s) => s.completed && !s.deleted)
        .toList();
    // 0.01kg 단위 정수로 더해 실수 오차를 피한다 (무게는 소수 둘째 자리까지)
    final centiKg = done.fold<int>(
      0,
      (sum, s) => sum + (double.parse(s.weightKg) * 100).round() * s.reps,
    );
    final duration = session == null
        ? Duration.zero
        : (session.endedAt ?? _now()).difference(session.startedAt);
    return SessionSummary(
      setCount: done.length,
      duration: duration,
      volumeKg: centiKg / 100,
    );
  }

  Future<LocalSet> _changeSet(
    String clientId,
    LocalSet Function(LocalSet current, DateTime updatedAt) change,
  ) => _serial(() async {
    final s = await _store.findSet(clientId);
    if (s == null) throw StateError('기기에 없는 세트: $clientId');
    final changed = change(s, _nextUpdatedAt(s.clientUpdatedAt));
    await _store.saveSet(changed);
    _engine.schedule();
    return changed;
  });

  /// 서버와 같은 범위인지 (set_input.dart 규칙을 화면과 같이 쓴다)
  static void _checkSet({String? weightKg, int? reps, String? rpe}) {
    final error =
        (weightKg == null ? null : weightError(weightKg)) ??
        (reps == null ? null : repsError('$reps')) ??
        (rpe == null ? null : rpeError(rpe));
    if (error != null) throw ArgumentError(error);
  }

  DateTime _now() => _clock().toUtc();

  /// 지금 시각. 이전 수정 시각보다 크지 않으면 이전 값 + 1µs
  DateTime _nextUpdatedAt(DateTime previous) {
    final now = _now();
    return now.isAfter(previous)
        ? now
        : previous.add(const Duration(microseconds: 1));
  }

  /// 바꾼 세트는 항상 전송 대기로 돌아간다 (실패 이유도 지움)
  static LocalSet _copySet(
    LocalSet s, {
    String? weightKg,
    int? reps,
    String? rpe,
    bool clearRpe = false,
    bool? completed,
    bool? deleted,
    DateTime? performedAt,
    required DateTime clientUpdatedAt,
  }) => LocalSet(
    clientId: s.clientId,
    sessionClientId: s.sessionClientId,
    exerciseId: s.exerciseId,
    exerciseOrder: s.exerciseOrder,
    setOrder: s.setOrder,
    weightKg: weightKg ?? s.weightKg,
    reps: reps ?? s.reps,
    rpe: clearRpe ? null : rpe ?? s.rpe,
    completed: completed ?? s.completed,
    deleted: deleted ?? s.deleted,
    performedAt: performedAt ?? s.performedAt,
    clientUpdatedAt: clientUpdatedAt,
  );
}

final workoutRecorderProvider = Provider<WorkoutRecorder>(
  (ref) => WorkoutRecorder(
    store: ref.watch(workoutStoreProvider),
    engine: ref.watch(syncEngineProvider),
    clock: ref.watch(clockProvider),
    currentUserId: ref.watch(currentUserIdProvider),
  ),
);
