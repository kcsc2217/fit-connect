import 'package:flutter/foundation.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 세트 줄 하나. 저장된 세트이거나, 값이 비어 아직 화면에만 있는 초안이다.
@immutable
class SetRow {
  const SetRow({
    required this.key,
    this.saved,
    required this.weightText,
    required this.repsText,
    this.error,
  });

  /// 저장된 세트로 만든 줄
  factory SetRow.fromSaved(LocalSet set) => SetRow(
    key: set.clientId,
    saved: set,
    weightText: set.weightKg,
    repsText: '${set.reps}',
  );

  /// 값이 비어 아직 저장하지 않은 줄
  factory SetRow.draft({String weight = '', String reps = ''}) =>
      SetRow(key: 'draft-${_drafts++}', weightText: weight, repsText: reps);

  static int _drafts = 0;

  /// 화면의 줄 이름표. 초안이 저장돼도 바뀌지 않는다 (바뀌면 입력 중인 칸의 포커스가 풀린다)
  final String key;

  /// null이면 초안 (기기에 없음)
  final LocalSet? saved;

  /// 칸에 보이는 값 (고치는 중인 값 포함. 저장값과 다를 수 있다)
  final String weightText;
  final String repsText;

  /// 범위 밖일 때 문구
  final String? error;

  bool get isDraft => saved == null;
  bool get completed => saved?.completed ?? false;

  SetRow copyWith({
    LocalSet? saved,
    String? weightText,
    String? repsText,
    String? error,
    bool clearError = false,
  }) => SetRow(
    key: key,
    saved: saved ?? this.saved,
    weightText: weightText ?? this.weightText,
    repsText: repsText ?? this.repsText,
    error: clearError ? null : error ?? this.error,
  );
}

/// 이 세션에서 고른 종목 하나와 그 세트 줄들
@immutable
class SessionExercise {
  const SessionExercise({
    required this.item,
    required this.exerciseOrder,
    required this.rows,
  });

  final ExerciseItem item;

  /// 이 종목의 세트에 저장하는 종목 순서 (exercise_order). 목록 위치와 다를 수 있다:
  /// 세트 없이 고르기만 한 종목은 이어서 열 때 복원되지 않아 빈 번호가 생긴다 (013 리뷰 1)
  final int exerciseOrder;
  final List<SetRow> rows;

  SessionExercise withRows(List<SetRow> rows) =>
      SessionExercise(item: item, exerciseOrder: exerciseOrder, rows: rows);
}

/// 기록 화면 상태
@immutable
class WorkoutViewState {
  const WorkoutViewState({
    required this.session,
    this.exercises = const [],
    this.current = -1,
    this.restEndsAt,
    this.restTotalSec = 0,
    this.summary,
  });

  final LocalSession session;

  /// 고른 순서 (= exercise_order)
  final List<SessionExercise> exercises;

  /// 지금 종목. 고른 종목이 없으면 -1
  final int current;

  /// 휴식 끝나는 시각 (UTC). null이면 휴식 중 아님
  final DateTime? restEndsAt;

  /// 휴식을 시작한 종목의 휴식 길이 (막대 비율). 지금 보는 종목과 다를 수 있다 (013 리뷰 6)
  final int restTotalSec;

  /// 운동을 마치면 채운다 → 완료 화면
  final SessionSummary? summary;

  SessionExercise? get currentExercise =>
      current >= 0 && current < exercises.length ? exercises[current] : null;

  WorkoutViewState copyWith({
    LocalSession? session,
    List<SessionExercise>? exercises,
    int? current,
    DateTime? restEndsAt,
    int? restTotalSec,
    bool clearRest = false,
    SessionSummary? summary,
  }) => WorkoutViewState(
    session: session ?? this.session,
    exercises: exercises ?? this.exercises,
    current: current ?? this.current,
    restEndsAt: clearRest ? null : restEndsAt ?? this.restEndsAt,
    restTotalSec: restTotalSec ?? this.restTotalSec,
    summary: summary ?? this.summary,
  );
}
