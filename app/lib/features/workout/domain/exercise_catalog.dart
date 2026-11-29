import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/core/network/api_exception.dart';
import 'package:trainer_ssaem/features/workout/data/workout_api.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 종목 사전. 서버에서 받아 기기에 저장하고, 받지 못하면 기기 저장본을 쓴다 (오프라인에서도 종목을 고른다).
class ExerciseCatalog {
  ExerciseCatalog({required this._store, required this._api});

  final WorkoutStore _store;
  final WorkoutApi _api;

  /// 저장본도 없으면 빈 목록 (013 화면이 안내한다)
  Future<List<ExerciseItem>> load() async {
    try {
      final items = await _api.exercises();
      await _store.replaceExercises(items);
      return items;
    } on AppException {
      return _store.exercises();
    }
  }
}

final exerciseCatalogProvider = Provider<ExerciseCatalog>(
  (ref) => ExerciseCatalog(
    store: ref.watch(workoutStoreProvider),
    api: ref.watch(workoutApiProvider),
  ),
);
