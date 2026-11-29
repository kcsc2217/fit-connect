import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_controller.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_state.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';

void main() {
  /// 회원 1로 로그인, 전송은 세기만, 종목 사전은 서버에서 받는다
  ProviderContainer containerOf() {
    final deps = TestDeps(
      storage: MemoryTokenStorage(tokens(jwt(1), 'r')),
      now: t0,
      extraOverrides: [
        syncEngineProvider.overrideWithValue(CountingSyncEngine()),
      ],
    );
    deps.adapter.on(
      'GET',
      exercisesPath,
      (_) => FakeResponse(200, exercisesJson()),
    );
    return deps.container();
  }

  /// 기록 화면을 연다 (autoDispose라 구독해 둔다)
  Future<WorkoutSessionController> open(ProviderContainer container) async {
    container.listen(workoutSessionControllerProvider, (_, _) {});
    await container.read(workoutSessionControllerProvider.future);
    return container.read(workoutSessionControllerProvider.notifier);
  }

  WorkoutViewState stateOf(ProviderContainer container) =>
      container.read(workoutSessionControllerProvider).requireValue;

  SetRow rowOf(ProviderContainer container, int row) =>
      stateOf(container).currentExercise!.rows[row];

  /// 이틀 전 벤치프레스 60kg × 10회 기록
  Future<void> benchHistory(ProviderContainer container) async {
    final store = container.read(workoutStoreProvider);
    final past = t0.subtract(const Duration(days: 2));
    await store.saveSession(session('past', startedAt: past).copyEnded(past));
    await store.saveSet(
      set('past-1', 'past', weightKg: '60', reps: 10, performedAt: past),
    );
  }

  test('끝내지 않은 세션이 없으면 새 세션을 만든다', () async {
    // given
    final container = containerOf();

    // when
    await open(container);

    // then
    final active = await container.read(workoutStoreProvider).activeSession();
    expect(active?.clientId, stateOf(container).session.clientId);
  });

  test('끝내지 않은 세션이 있으면 그 세션의 세트를 종목별로 다시 연다', () async {
    // given: 벤치프레스(첫 종목) 세트 2개 중 1개는 지움, 백 스쿼트(둘째 종목) 세트 1개
    final container = containerOf();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('s'));
    await store.saveSet(set('b1', 's', exerciseId: bench.id));
    await store.saveSet(
      set('b2', 's', exerciseId: bench.id, setOrder: 1, deleted: true),
    );
    await store.saveSet(
      set('q1', 's', exerciseId: squat.id).withExerciseOrder(1),
    );

    // when
    await open(container);

    // then
    final shape = stateOf(container).exercises
        .map((e) => '${e.item.nameKo}:${e.rows.length}')
        .join(',');
    expect(shape, '벤치프레스:1,백 스쿼트:1');
  });

  test('종목을 더하면 지난 기록 값으로 첫 세트를 채워 저장한다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);

    // when
    await controller.addExercise(bench);

    // then
    final row = rowOf(container, 0);
    final saved = await container
        .read(workoutStoreProvider)
        .findSet(row.saved!.clientId);
    expect((saved?.weightKg, saved?.reps), ('60', 10));
  });

  test('지난 기록이 없으면 빈 초안 줄을 만들고 저장하지 않는다', () async {
    // given
    final container = containerOf();
    final controller = await open(container);

    // when
    await controller.addExercise(bench);

    // then
    final sets = await container
        .read(workoutStoreProvider)
        .setsOfSession(stateOf(container).session.clientId);
    expect((rowOf(container, 0).isDraft, sets.length), (true, 0));
  });

  test('초안 줄에 무게와 횟수를 모두 넣으면 그때 세트로 저장한다', () async {
    // given
    final container = containerOf();
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.editRow(0, weight: '60');

    // when
    await controller.editRow(0, reps: '10');

    // then
    final sets = await container
        .read(workoutStoreProvider)
        .setsOfSession(stateOf(container).session.clientId);
    expect(sets.map((s) => '${s.weightKg}x${s.reps}').join(','), '60x10');
  });

  test('맨몸 종목은 지난 기록이 없으면 무게 0으로 채운다', () async {
    // given
    final container = containerOf();
    final controller = await open(container);

    // when
    await controller.addExercise(pushUp);

    // then
    expect(rowOf(container, 0).weightText, '0');
  });

  test('세트를 추가하면 앞 세트 값으로 채운다', () async {
    // given: 지난 기록 60kg으로 시작해 첫 세트를 62.5kg으로 고침
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.editRow(0, weight: '62.5');

    // when
    await controller.addSet();

    // then
    final row = rowOf(container, 1);
    expect((row.weightText, row.repsText, row.isDraft), ('62.5', '10', false));
  });

  test('범위 밖 무게를 넣으면 저장하지 않고 오류 문구를 보여 준다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);
    final savedId = rowOf(container, 0).saved!.clientId;

    // when
    await controller.editRow(0, weight: '1000');

    // then
    final saved = await container.read(workoutStoreProvider).findSet(savedId);
    expect((rowOf(container, 0).error != null, saved?.weightKg), (true, '60'));
  });

  test('체크하면 완료로 저장하고 종목 휴식 시간만큼 휴식을 시작한다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);

    // when
    await controller.toggleComplete(0);

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSet(rowOf(container, 0).saved!.clientId);
    expect(
      (saved?.completed, stateOf(container).restEndsAt),
      (true, t0.add(const Duration(seconds: 90))),
    );
  });

  test('완료된 세트를 다시 체크하면 완료를 취소하고 휴식을 닫는다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.toggleComplete(0);

    // when
    await controller.toggleComplete(0);

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSet(rowOf(container, 0).saved!.clientId);
    expect((saved?.completed, stateOf(container).restEndsAt), (false, null));
  });

  test('세트를 지우면 목록에서 빠지고 삭제 표시로 저장된다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);
    final savedId = rowOf(container, 0).saved!.clientId;

    // when
    await controller.deleteRow(0);

    // then
    final saved = await container.read(workoutStoreProvider).findSet(savedId);
    expect(
      (stateOf(container).currentExercise!.rows.length, saved?.deleted),
      (0, true),
    );
  });

  test('운동을 마치면 종료 시각을 저장하고 요약을 채운다', () async {
    // given: 완료 세트 1개
    final container = containerOf();
    await benchHistory(container);
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.toggleComplete(0);

    // when
    await controller.finish();

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSession(stateOf(container).session.clientId);
    expect((saved?.endedAt, stateOf(container).summary?.setCount), (t0, 1));
  });
}
