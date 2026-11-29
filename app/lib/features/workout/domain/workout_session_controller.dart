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
class WorkoutSessionController extends AsyncNotifier<WorkoutViewState> {
  WorkoutRecorder get _recorder => ref.read(workoutRecorderProvider);
  WorkoutStore get _store => ref.read(workoutStoreProvider);
  WorkoutViewState get _s => state.requireValue;
  String get _sessionId => _s.session.clientId;

  /// 동작을 하나씩 차례로 한다. 칸을 빠르게 고치면 동작이 겹치는데, 겹치면 앞 동작이 바꾼 상태를
  /// 뒤 동작이 못 보고 덮어쓰거나, 초안 줄을 두 번 저장(세트 중복)할 수 있다.
  Future<void> _tail = Future<void>.value();

  Future<void> _serial(Future<void> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _emit(WorkoutViewState next) => state = AsyncData(next);

  /// 끝나지 않은 세션이 있으면 이어서, 없으면 새로 시작한다
  @override
  Future<WorkoutViewState> build() async {
    final active = await _store.activeSession();
    if (active == null) {
      return WorkoutViewState(session: await _recorder.startSession());
    }
    final sets = (await _store.setsOfSession(active.clientId))
        .where((s) => !s.deleted)
        .toList();
    if (sets.isEmpty) return WorkoutViewState(session: active);

    final byId = {
      for (final e in await ref.read(exerciseCatalogProvider).load()) e.id: e,
    };
    // 종목 순서대로 묶는다 (setsOfSession이 종목 순서·세트 순서로 돌려준다)
    final exercises = <SessionExercise>[];
    for (final s in sets) {
      final last = exercises.isEmpty ? null : exercises.last;
      final row = SetRow.fromSaved(s);
      if (last != null &&
          last.item.id == s.exerciseId &&
          last.rows.last.saved!.exerciseOrder == s.exerciseOrder) {
        exercises[exercises.length - 1] = last.withRows([...last.rows, row]);
      } else {
        exercises.add(
          SessionExercise(
            item: byId[s.exerciseId] ?? _unknown(s.exerciseId),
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

  /// 종목을 더하고 그 종목으로 간다. 이미 고른 종목이면 그 종목으로만 간다
  Future<void> addExercise(ExerciseItem item) => _serial(() async {
    final existing = _s.exercises.indexWhere((e) => e.item.id == item.id);
    if (existing >= 0) {
      _emit(_s.copyWith(current: existing));
      return;
    }
    final index = _s.exercises.length;
    final row = await _newRow(item, exerciseOrder: index, setOrder: 0);
    _emit(
      _s.copyWith(
        exercises: [
          ..._s.exercises,
          SessionExercise(item: item, rows: [row]),
        ],
        current: index,
      ),
    );
  });

  /// 이 세션의 다른 종목으로
  void select(int index) => _emit(_s.copyWith(current: index));

  /// 지금 종목에 세트 줄을 더한다 (같은 세션의 앞 세트 값으로)
  Future<void> addSet() => _serial(() async {
    final ex = _s.currentExercise;
    if (ex == null) return;
    final row = await _newRow(
      ex.item,
      exerciseOrder: _s.current,
      setOrder: _nextSetOrder(ex.rows),
    );
    _replaceRows([...ex.rows, row]);
  });

  /// 지금 종목의 [row]번째 줄 값을 고친다. 둘 다 형식이 맞으면 저장(초안이면 새 세트),
  /// 범위 밖이면 오류 문구만 보이고 저장값은 그대로 둔다. 칸이 비어 있으면(입력 중) 저장하지 않는다
  Future<void> editRow(int row, {String? weight, String? reps}) =>
      _serial(() async {
        final ex = _s.currentExercise;
        if (ex == null || row >= ex.rows.length) return;
        final r = ex.rows[row].copyWith(
          weightText: weight,
          repsText: reps,
          clearError: true,
        );
        final error = _inputError(r);
        if (error != null || r.weightText.isEmpty || r.repsText.isEmpty) {
          _replaceRow(row, r.copyWith(error: error));
          return;
        }
        _replaceRow(row, await _save(r, ex, completed: r.completed));
      });

  /// 완료 체크/취소. 완료로 바꾸면 종목 휴식 시간만큼 휴식을 시작하고, 취소하면 휴식을 닫는다.
  /// 초안 줄은 무게·횟수가 맞아야 체크된다
  Future<void> toggleComplete(int row) => _serial(() async {
    final ex = _s.currentExercise;
    if (ex == null || row >= ex.rows.length) return;
    final r = ex.rows[row];
    final error =
        _inputError(r) ??
        (r.weightText.isEmpty || r.repsText.isEmpty ? '무게와 횟수를 넣어 주세요' : null);
    if (error != null) {
      _replaceRow(row, r.copyWith(error: error));
      return;
    }
    final completed = !r.completed;
    final saved = await _save(r, ex, completed: completed);
    final restEndsAt = _now().add(Duration(seconds: ex.item.defaultRestSec));
    _emit(
      _withRow(row, saved).copyWith(
        restEndsAt: completed ? restEndsAt : null,
        clearRest: !completed,
      ),
    );
  });

  /// 줄을 지운다. 저장된 세트는 행을 남기고 삭제 표시를 보낸다 (tombstone)
  Future<void> deleteRow(int row) => _serial(() async {
    final ex = _s.currentExercise;
    if (ex == null || row >= ex.rows.length) return;
    final saved = ex.rows[row].saved;
    if (saved != null) await _recorder.deleteSet(saved.clientId);
    _replaceRows([...ex.rows]..removeAt(row));
  });

  /// 휴식을 닫는다 (건너뛰기, 시간 끝남)
  void endRest() {
    if (_s.restEndsAt != null) _emit(_s.copyWith(clearRest: true));
  }

  /// 운동을 마친다 (종료 시각 저장, 완료 화면 요약)
  Future<void> finish() => _serial(() async {
    final finished = await _recorder.finishSession(_sessionId);
    final summary = await _recorder.summary(_sessionId);
    _emit(_s.copyWith(session: finished, summary: summary, clearRest: true));
  });

  // ---- 내부 ----

  DateTime _now() => ref.read(clockProvider)().toUtc();

  /// 새 세트 줄. 기본값(FR-28: 같은 세션의 앞 세트 → 지난 기록)이 다 있으면 바로 저장, 아니면 초안.
  /// 맨몸 종목은 무게가 없으면 0
  Future<SetRow> _newRow(
    ExerciseItem item, {
    required int exerciseOrder,
    required int setOrder,
  }) async {
    final d = await _recorder.defaultsFor(_sessionId, item.id);
    final weight = d.weightKg ?? (item.loadType == 'BODYWEIGHT' ? '0' : null);
    final reps = d.reps;
    if (weight == null || reps == null) {
      return SetRow.draft(weight: weight ?? '', reps: reps?.toString() ?? '');
    }
    return SetRow.fromSaved(
      await _recorder.addSet(
        sessionClientId: _sessionId,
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
    final reps = int.parse(r.repsText);
    final saved = r.saved;
    final LocalSet result;
    if (saved == null) {
      result = await _recorder.addSet(
        sessionClientId: _sessionId,
        exerciseId: ex.item.id,
        exerciseOrder: _s.current,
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
      result = await _recorder.updateSet(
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

  /// 다음 세트 순서: 저장된 세트의 가장 큰 순서 + 1 (지운 줄이 있어도 겹치지 않게)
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

  WorkoutViewState _withRow(int row, SetRow value) {
    final ex = _s.currentExercise!;
    final rows = [...ex.rows]..[row] = value;
    return _withRows(rows);
  }

  WorkoutViewState _withRows(List<SetRow> rows) {
    final exercises = [..._s.exercises]
      ..[_s.current] = _s.currentExercise!.withRows(rows);
    return _s.copyWith(exercises: exercises);
  }

  void _replaceRow(int row, SetRow value) => _emit(_withRow(row, value));

  void _replaceRows(List<SetRow> rows) => _emit(_withRows(rows));
}

/// 기록 화면을 떠나면 버린다. 다시 열면 기기 DB에서 이어서 그린다
final workoutSessionControllerProvider =
    AsyncNotifierProvider.autoDispose<
      WorkoutSessionController,
      WorkoutViewState
    >(WorkoutSessionController.new);
