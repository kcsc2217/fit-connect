import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/exercise_catalog.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';

void main() {
  test('종목 사전을 받아 기기에 저장한다', () async {
    // given
    final deps = TestDeps(storage: MemoryTokenStorage(tokens(jwt(1), 'r')));
    deps.adapter.on(
      'GET',
      exercisesPath,
      (_) =>
          FakeResponse(200, [exerciseJson(1, '벤치프레스'), exerciseJson(2, '스쿼트')]),
    );
    final container = deps.container();

    // when
    await container.read(exerciseCatalogProvider).load();

    // then
    final saved = await container.read(workoutStoreProvider).exercises();
    expect(saved.map((e) => e.nameKo).join(','), '벤치프레스,스쿼트');
  });

  test('종목 사전을 받지 못하면 기기에 저장된 사전을 쓴다', () async {
    // given: 기기에 저장본이 있고 서버에 연결되지 않는다
    final deps = TestDeps(storage: MemoryTokenStorage(tokens(jwt(1), 'r')));
    deps.adapter.on('GET', exercisesPath, (req) => throw offline(req));
    final container = deps.container();
    await container.read(workoutStoreProvider).replaceExercises(const [
      ExerciseItem(
        id: 1,
        code: 'EX_1',
        nameKo: '벤치프레스',
        bodyPart: 'CHEST',
        loadType: 'BARBELL',
        defaultRestSec: 90,
      ),
    ]);

    // when
    final items = await container.read(exerciseCatalogProvider).load();

    // then
    expect(items.map((e) => e.nameKo).join(','), '벤치프레스');
  });
}
