import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/core/time/clock.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/exercise_catalog.dart';
import 'package:trainer_ssaem/features/workout/domain/set_input.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_recorder.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_state.dart';

/// 기록 화면 상태와 동작 (계획 013). 쓰기는 모두 WorkoutRecorder로 하고,
/// 화면에 그릴 값은 기록기가 돌려준 값으로 바꾼다 (DB를 다시 읽지 않음).
///
/// 줄 동작은 목록 위치가 아니라 줄 이름표([SetRow.key])로 줄을 찾는다. 동작은 차례로 처리되므로
/// 처리되는 시점에는 사용자가 이미 다른 종목을 보고 있을 수 있다 (013 리뷰 2).
class WorkoutSessionController extends AsyncNotifier<WorkoutViewState> {
  WorkoutRecorder get _recorder => ref.read(workoutRecorderProvider);
  WorkoutStore get _store => ref.read(workoutStoreProvider);
  WorkoutViewState get _s => state.requireValue;

  /// 동작을 하나씩 차례로 한다. 칸을 빠르게 고치면 동작이 겹치는데, 겹치면 앞 동작이 바꾼 상태를
  /// 뒤 동작이 못 보고 덮어쓰거나, 초안 줄을 두 번 저장(세트 중복)할 수 있다.
  Future<void> _tail = Future<void>.value();

  /// 화면을 떠나 provider가 정리된 뒤 차례가 온 동작은 건너뛴다 (그 화면의 입력이라 반영할 곳이 없다)
  Future<void> _serial(Future<void> Function() action) =>
      _chain(() => ref.mounted ? action() : Future<void>.value());

  Future<void> _chain(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// 화면을 떠나 provider가 정리됐으면 버린다 (기기 저장은 이미 끝남, 013 리뷰 5)
  void _emit(WorkoutViewState next) {
    if (ref.mounted) state = AsyncData(next);
  }

  /// 오래 방치된 운동은 마친 뒤, 끝나지 않은 세션이 있으면 이어서, 없으면 새로 시작한다
  @override
  Future<WorkoutViewState> build() async {
    final recorder = _recorder;
    final store = _store;
    await recorder.closeStaleSessions();
    final active = await store.activeSession();
    if (active == null) {
      return WorkoutViewState(session: await recorder.startSession());
    }
    final sets = (await store.setsOfSession(active.clientId))
        .where((s) => !s.deleted)
        .toList();
    if (sets.isEmpty) return WorkoutViewState(session: active);

    final byId = await _exerciseNames(store, sets);
    // 종목 순서별로 묶는다 (setsOfSession이 종목 순서·세트 순서로 돌려준다).
    // 빈 순서(세트 없이 고르기만 한 종목)가 있어도 저장된 순서 값을 그대로 쓴다 (013 리뷰 1)
    final exercises = <SessionExercise>[];
    for (final s in sets) {
      final last = exercises.lastOrNull;
      final row = SetRow.fromSaved(s);
      if (last != null &&
          last.item.id == s.exerciseId &&
          last.exerciseOrder == s.exerciseOrder) {
        exercises[exercises.length - 1] = last.withRows([...last.rows, row]);
      } else {
        exercises.add(
          SessionExercise(
            item: byId[s.exerciseId] ?? _unknown(s.exerciseId),
            exerciseOrder: s.exerciseOrder,
            rows: [row],
          ),
        );
      }
    }
    return WorkoutViewState(
      session: active,
      exercises: exercises,
      current: exercises.length - 1,
    );
  }

  /// 종목 이름은 기기 저장본으로 먼저 찾는다. 모르는 종목이 있을 때만 서버에서 받는다
  /// (연결이 매달리면 이어서 열기가 타임아웃까지 멈추므로, 013 리뷰 3)
  Future<Map<int, ExerciseItem>> _exerciseNames(
    WorkoutStore store,
    List<LocalSet> sets,
  ) async {
    var byId = {for (final e in await store.exercises()) e.id: e};
    if (sets.any((s) => !byId.containsKey(s.exerciseId))) {
      byId = {
        for (final e in await ref.read(exerciseCatalogProvider).load()) e.id: e,
      };
    }
    return byId;
  }

  /// 종목을 더하고 그 종목으로 간다. 이미 고른 종목이면 그 종목으로만 간다.
  /// 새 종목의 순서는 이 세션에서 쓴 가장 큰 순서 + 1 (이어서 연 세션에 빈 번호가 있어도 겹치지 않게)
  Future<void> addExercise(ExerciseItem item) => _serial(() async {
    final existing = _s.exercises.indexWhere((e) => e.item.id == item.id);
    if (existing >= 0) {
      _emit(_s.copyWith(current: existing));
      return;
    }
    final order =
        _s.exercises.fold<int>(-1, (m, e) => max(m, e.exerciseOrder)) + 1;
    final row = await _newRow(item, exerciseOrder: order, setOrder: 0);
    if (!ref.mounted) return;
    _emit(
      _s.copyWith(
        exercises: [
          ..._s.exercises,
          SessionExercise(item: item, exerciseOrder: order, rows: [row]),
        ],
        current: _s.exercises.length,
      ),
    );
  });

  /// 이 세션의 다른 종목으로
  void select(int index) => _emit(_s.copyWith(current: index));

  /// 지금 종목에 세트 줄을 더한다 (같은 세션의 앞 세트 값으로).
  /// 누른 순간의 종목을 기억해 둔다 (처리 전에 종목을 바꿔도 그 종목에 더한다)
  Future<void> addSet() {
    final order = _s.currentExercise?.exerciseOrder;
    return _serial(() async {
      final i = _s.exercises.indexWhere((e) => e.exerciseOrder == order);
      if (i < 0) return;
      final ex = _s.exercises[i];
      final row = await _newRow(
        ex.item,
        exerciseOrder: ex.exerciseOrder,
        setOrder: _nextSetOrder(ex.rows),
      );
      if (!ref.mounted) return;
      final now = _s.exercises[i];
      _emit(_withRows(i, [...now.rows, row]));
    });
  }

  /// [rowKey] 줄의 값을 고친다. 둘 다 형식이 맞으면 저장(초안이면 새 세트),
  /// 범위 밖이면 오류 문구만 보이고 저장값은 그대로 둔다. 칸이 비어 있으면(입력 중) 저장하지 않는다
  Future<void> editRow(String rowKey, {String? weight, String? reps}) =>
      _serial(() async {
        final at = _find(rowKey);
        if (at == null) return;
        final (ex, row) = at;
        final r = _s.exercises[ex].rows[row].copyWith(
          weightText: weight,
          repsText: reps,
          clearError: true,
        );
        final error = _inputError(r);
        if (error != null || r.weightText.isEmpty || r.repsText.isEmpty) {
          _emit(_withRow(ex, row, r.copyWith(error: error)));
          return;
        }
        final saved = await _save(r, _s.exercises[ex], completed: r.completed);
        _replace(rowKey, saved);
      });

  /// 완료 체크/취소. 완료로 바꾸면 그 종목 휴식 시간만큼 휴식을 시작하고, 취소하면 휴식을 닫는다.
  /// 초안 줄은 무게·횟수가 맞아야 체크된다
  Future<void> toggleComplete(String rowKey) => _serial(() async {
    final at = _find(rowKey);
    if (at == null) return;
    final (ex, row) = at;
    final exercise = _s.exercises[ex];
    final r = exercise.rows[row];
    final error =
        _inputError(r) ??
        (r.weightText.isEmpty || r.repsText.isEmpty ? '무게와 횟수를 넣어 주세요' : null);
    if (error != null) {
      _emit(_withRow(ex, row, r.copyWith(error: error)));
      return;
    }
    final completed = !r.completed;
    final saved = await _save(r, exercise, completed: completed);
    if (!ref.mounted) return;
    final restSec = exercise.item.defaultRestSec;
    final next = _replaced(rowKey, saved);
    _emit(
      completed
          ? next.copyWith(
              restEndsAt: _now().add(Duration(seconds: restSec)),
              restTotalSec: restSec,
            )
          : next.copyWith(clearRest: true),
    );
  });

  /// 줄을 지운다. 저장된 세트는 행을 남기고 삭제 표시를 보낸다 (tombstone)
  Future<void> deleteRow(String rowKey) => _serial(() async {
    final at = _find(rowKey);
    if (at == null) return;
    final saved = _s.exercises[at.$1].rows[at.$2].saved;
    if (saved != null) await _recorder.deleteSet(saved.clientId);
    final now = _find(rowKey);
    if (!ref.mounted || now == null) return;
    final (ex, row) = now;
    _emit(_withRows(ex, [..._s.exercises[ex].rows]..removeAt(row)));
  });

  /// 휴식을 닫는다 (건너뛰기, 시간 끝남)
  void endRest() {
    if (_s.restEndsAt != null) _emit(_s.copyWith(clearRest: true));
  }

  /// 운동을 마친다 (종료 시각 저장, 완료 화면 요약).
  /// 누른 직후 화면을 떠나도 마치기는 끝까지 저장한다: 필요한 것을 누른 순간 잡아 두고 ref를 다시 읽지 않는다 (013 리뷰 5)
  Future<void> finish() {
    final recorder = _recorder;
    final sessionId = _s.session.clientId;
    return _chain(() async {
      final finished = await recorder.finishSession(sessionId);
      final summary = await recorder.summary(sessionId);
      if (!ref.mounted) return;
      _emit(_s.copyWith(session: finished, summary: summary, clearRest: true));
    });
  }

  // ---- 내부 ----

  DateTime _now() => ref.read(clockProvider)().toUtc();

  /// 줄 이름표로 (종목 위치, 줄 위치)를 찾는다
  (int, int)? _find(String rowKey) {
    for (final (i, e) in _s.exercises.indexed) {
      final j = e.rows.indexWhere((r) => r.key == rowKey);
      if (j >= 0) return (i, j);
    }
    return null;
  }

  /// 새 세트 줄. 기본값(FR-28: 같은 세션의 앞 세트 → 지난 기록)이 다 있으면 바로 저장, 아니면 초안.
  /// 맨몸 종목은 무게가 없으면 0
  Future<SetRow> _newRow(
    ExerciseItem item, {
    required int exerciseOrder,
    required int setOrder,
  }) async {
    final recorder = _recorder;
    final sessionId = _s.session.clientId;
    final d = await recorder.defaultsFor(sessionId, item.id);
    final weight = d.weightKg ?? (item.loadType == 'BODYWEIGHT' ? '0' : null);
    final reps = d.reps;
    if (weight == null || reps == null) {
      return SetRow.draft(weight: weight ?? '', reps: reps?.toString() ?? '');
    }
    return SetRow.fromSaved(
      await recorder.addSet(
        sessionClientId: sessionId,
        exerciseId: item.id,
        exerciseOrder: exerciseOrder,
        setOrder: setOrder,
        weightKg: weight,
        reps: reps,
      ),
    );
  }

  /// 줄을 저장한다: 초안이면 새 세트, 저장된 줄이면 바뀐 값만 고친다
  Future<SetRow> _save(
    SetRow r,
    SessionExercise ex, {
    required bool completed,
  }) async {
    final recorder = _recorder;
    final reps = int.parse(r.repsText);
    final saved = r.saved;
    final LocalSet result;
    if (saved == null) {
      result = await recorder.addSet(
        sessionClientId: _s.session.clientId,
        exerciseId: ex.item.id,
        exerciseOrder: ex.exerciseOrder,
        setOrder: _nextSetOrder(ex.rows),
        weightKg: r.weightText,
        reps: reps,
        completed: completed,
      );
    } else if (saved.weightKg == r.weightText &&
        saved.reps == reps &&
        saved.completed == completed) {
      return r;
    } else {
      result = await recorder.updateSet(
        saved.clientId,
        weightKg: r.weightText,
        reps: reps,
        completed: completed,
      );
    }
    return r.copyWith(saved: result, clearError: true);
  }

  /// 비어 있지 않은 칸의 범위 오류
  static String? _inputError(SetRow r) =>
      (r.weightText.isEmpty ? null : weightError(r.weightText)) ??
      (r.repsText.isEmpty ? null : repsError(r.repsText));

  /// 다음 세트 순서: 화면에 있는 저장된 세트의 가장 큰 순서 + 1.
  /// 마지막 줄을 지운 뒤면 지운 세트와 같은 순서를 다시 쓸 수 있다 (순서에 유니크 제약이 없고 지운 행은 읽을 때 뺀다)
  static int _nextSetOrder(List<SetRow> rows) =>
      rows.fold<int>(-1, (m, r) => max(m, r.saved?.setOrder ?? -1)) + 1;

  /// 사전에서 빠진 종목 (기록은 남아 있음)
  static ExerciseItem _unknown(int id) => ExerciseItem(
    id: id,
    code: '',
    nameKo: '종목 $id',
    bodyPart: '',
    loadType: '',
    defaultRestSec: 90,
  );

  WorkoutViewState _withRow(int ex, int row, SetRow value) =>
      _withRows(ex, [..._s.exercises[ex].rows]..[row] = value);

  WorkoutViewState _withRows(int ex, List<SetRow> rows) {
    final exercises = [..._s.exercises]..[ex] = _s.exercises[ex].withRows(rows);
    return _s.copyWith(exercises: exercises);
  }

  /// 저장이 끝난 뒤 그 줄을 다시 찾아 바꾼 상태 (그사이 지워졌으면 그대로)
  WorkoutViewState _replaced(String rowKey, SetRow value) {
    final at = _find(rowKey);
    return at == null ? _s : _withRow(at.$1, at.$2, value);
  }

  void _replace(String rowKey, SetRow value) {
    if (ref.mounted) _emit(_replaced(rowKey, value));
  }
}

/// 기록 화면을 떠나면 버린다. 다시 열면 기기 DB에서 이어서 그린다
final workoutSessionControllerProvider =
    AsyncNotifierProvider.autoDispose<
      WorkoutSessionController,
      WorkoutViewState
    >(WorkoutSessionController.new);
