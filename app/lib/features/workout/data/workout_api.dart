import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/core/network/api_exception.dart';
import 'package:trainer_ssaem/features/auth/data/auth_dio.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 운동 기록 API (서버 011). 실패는 AppException으로 던진다 (만료면 인터셉터가 먼저 갱신을 시도한다).
class WorkoutApi {
  WorkoutApi(this._dio);

  final Dio _dio;

  /// POST /api/v1/workouts/sync. 항목별 결과를 돌려준다
  Future<List<SyncItemResult>> sync(Map<String, Object?> body) async {
    final Map<String, dynamic> data;
    try {
      data = (await _dio.post<Map<String, dynamic>>(
        '/api/v1/workouts/sync',
        data: body,
      )).data!;
    } on DioException catch (e) {
      throw toAppException(e);
    }
    return (data['results'] as List<dynamic>).map((item) {
      final r = item as Map<String, dynamic>;
      return SyncItemResult(
        clientId: r['clientId'] as String,
        type: r['type'] == SyncItemType.session.wire
            ? SyncItemType.session
            : SyncItemType.set,
        outcome: r['outcome'] as String,
        reason: r['reason'] as String?,
      );
    }).toList();
  }

  /// GET /api/v1/exercises
  Future<List<ExerciseItem>> exercises() async {
    final List<dynamic> data;
    try {
      data = (await _dio.get<List<dynamic>>('/api/v1/exercises')).data!;
    } on DioException catch (e) {
      throw toAppException(e);
    }
    return data.map((item) {
      final e = item as Map<String, dynamic>;
      return ExerciseItem(
        id: e['id'] as int,
        code: e['code'] as String,
        nameKo: e['nameKo'] as String,
        bodyPart: e['bodyPart'] as String,
        loadType: e['loadType'] as String,
        defaultRestSec: e['defaultRestSec'] as int,
      );
    }).toList();
  }
}

/// 묶음 동기화 요청 본문. 시각은 마이크로초까지 ISO-8601(UTC), 무게·RPE는 JSON 숫자
Map<String, Object?> syncRequestBody(PendingBatch batch) {
  String iso(DateTime t) => t.toUtc().toIso8601String();
  return {
    'sessions': [
      for (final s in batch.sessions)
        {
          'clientId': s.clientId,
          'startedAt': iso(s.startedAt),
          'endedAt': s.endedAt == null ? null : iso(s.endedAt!),
          'conditionNote': s.conditionNote,
          'deleted': s.deleted,
          'clientUpdatedAt': iso(s.clientUpdatedAt),
        },
    ],
    'sets': [
      for (final s in batch.sets)
        {
          'clientId': s.clientId,
          'sessionClientId': s.sessionClientId,
          'exerciseId': s.exerciseId,
          'exerciseOrder': s.exerciseOrder,
          'setOrder': s.setOrder,
          'weightKg': num.parse(s.weightKg),
          'reps': s.reps,
          'rpe': s.rpe == null ? null : num.parse(s.rpe!),
          'completed': s.completed,
          'deleted': s.deleted,
          'performedAt': iso(s.performedAt),
          'clientUpdatedAt': iso(s.clientUpdatedAt),
        },
    ],
  };
}

final workoutApiProvider = Provider<WorkoutApi>(
  (ref) => WorkoutApi(ref.watch(authDioProvider)),
);
