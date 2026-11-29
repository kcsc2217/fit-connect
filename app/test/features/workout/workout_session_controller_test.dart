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

typedef FakeAdapterSetup = void Function(FakeHttpAdapter adapter);

void main() {
  /// 회원 1로 로그인, 전송은 세기만, 종목 사전은 서버에서 받는다
  ProviderContainer containerOf({FakeAdapterSetup? setup, DateTime? now}) {
    final deps = TestDeps(
      storage: MemoryTokenStorage(tokens(jwt(1), 'r')),
      now: now ?? t0,
      extraOverrides: [
        syncEngineProvider.overrideWithValue(CountingSyncEngine()),
      ],
    );
    deps.adapter.on(
      'GET',
      exercisesPath,
      (_) => FakeResponse(200, exercisesJson()),
    );
    setup?.call(deps.adapter);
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
    await controller.editRow(rowOf(container, 0).key, weight: '60');

    // when
    await controller.editRow(rowOf(container, 0).key, reps: '10');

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
    await controller.editRow(rowOf(container, 0).key, weight: '62.5');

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
    await controller.editRow(rowOf(container, 0).key, weight: '1000');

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
    await controller.toggleComplete(rowOf(container, 0).key);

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
    await controller.toggleComplete(rowOf(container, 0).key);

    // when
    await controller.toggleComplete(rowOf(container, 0).key);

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
    await controller.deleteRow(rowOf(container, 0).key);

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
    await controller.toggleComplete(rowOf(container, 0).key);

    // when
    await controller.finish();

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSession(stateOf(container).session.clientId);
    expect((saved?.endedAt, stateOf(container).summary?.setCount), (t0, 1));
  });

  test('사이에 빠진 종목이 있어도 이어서 연 뒤 같은 종목의 세트는 한 묶음으로 남는다', () async {
    // given: 벤치(순서 0) 다음 스쿼트(순서 1)는 초안만 있다가 빠졌고, 푸시업은 순서 2로 저장됨
    final container = containerOf();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('s'));
    await store.saveSet(set('b1', 's', exerciseId: bench.id));
    await store.saveSet(
      set('p1', 's', exerciseId: pushUp.id, weightKg: '0').withExerciseOrder(2),
    );
    final controller = await open(container);

    // when: 푸시업에 세트를 더한다
    await controller.addSet();

    // then
    final orders = (await store.setsOfSession('s'))
        .where((s) => s.exerciseId == pushUp.id)
        .map((s) => s.exerciseOrder)
        .toSet();
    expect(orders.join(','), '2');
  });

  test('새 종목은 이 세션에서 쓴 가장 큰 종목 순서 다음 값을 받는다', () async {
    // given: 이어서 연 세션에 순서 2인 푸시업이 있다
    final container = containerOf();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('s'));
    await store.saveSet(set('b1', 's', exerciseId: bench.id));
    await store.saveSet(
      set('p1', 's', exerciseId: pushUp.id, weightKg: '0').withExerciseOrder(2),
    );
    await benchHistory(container); // 스쿼트에는 기록이 없으니 초안이 된다
    final controller = await open(container);

    // when
    await controller.addExercise(squat);

    // then
    expect(stateOf(container).currentExercise!.exerciseOrder, 3);
  });

  test('수정 중에 다른 종목으로 바꿔도 수정은 원래 종목의 세트에 저장된다', () async {
    // given: 벤치(60kg)와 스쿼트(60kg)를 고르고 벤치를 보고 있다
    final container = containerOf();
    final store = container.read(workoutStoreProvider);
    final past = t0.subtract(const Duration(days: 2));
    await store.saveSession(session('past', startedAt: past).copyEnded(past));
    await store.saveSet(
      set('pb', 'past', exerciseId: bench.id, performedAt: past),
    );
    await store.saveSet(
      set('pq', 'past', exerciseId: squat.id, performedAt: past),
    );
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.addExercise(squat);
    controller.select(0);
    final benchRow = rowOf(container, 0);

    // when: 벤치 무게를 고치는 동작이 끝나기 전에 스쿼트로 간다
    final editing = controller.editRow(benchRow.key, weight: '100');
    controller.select(1);
    await editing;

    // then
    final squatSet = stateOf(container).exercises[1].rows.single.saved!;
    expect(
      (
        (await store.findSet(benchRow.saved!.clientId))?.weightKg,
        (await store.findSet(squatSet.clientId))?.weightKg,
      ),
      ('100', '60'),
    );
  });

  test('이어서 열 때 기기에 종목 사전이 있으면 서버에 묻지 않는다', () async {
    // given
    var asked = 0;
    final container = containerOf(
      setup: (adapter) => adapter.on('GET', exercisesPath, (_) {
        asked++;
        return FakeResponse(200, exercisesJson());
      }),
    );
    final store = container.read(workoutStoreProvider);
    await store.replaceExercises(allExercises);
    await store.saveSession(session('s'));
    await store.saveSet(set('b1', 's', exerciseId: bench.id));

    // when
    await open(container);

    // then
    expect(
      (asked, stateOf(container).exercises.single.item.nameKo),
      (0, '벤치프레스'),
    );
  });

  test('마치기를 누르자마자 화면을 떠나도 운동은 마쳐진다', () async {
    // given
    final container = containerOf();
    await benchHistory(container);
    final store = container.read(workoutStoreProvider);
    final controller = await open(container);
    await controller.addExercise(bench);
    final sessionId = stateOf(container).session.clientId;

    // when: 마치기를 누르고 바로 화면이 정리된다
    final finishing = controller.finish();
    container.dispose();
    await finishing;

    // then
    expect((await store.findSession(sessionId))?.endedAt, t0);
  });

  test('다른 종목으로 가도 휴식 길이는 휴식을 시작한 종목 기준이다', () async {
    // given: 벤치(휴식 90초) 세트를 체크했다
    final container = containerOf();
    final store = container.read(workoutStoreProvider);
    final past = t0.subtract(const Duration(days: 2));
    await store.saveSession(session('past', startedAt: past).copyEnded(past));
    await store.saveSet(
      set('pb', 'past', exerciseId: bench.id, performedAt: past),
    );
    final controller = await open(container);
    await controller.addExercise(bench);
    await controller.toggleComplete(rowOf(container, 0).key);
    await controller.addExercise(squat);

    // when: 스쿼트(휴식 120초)로 간다
    controller.select(1);

    // then
    expect(stateOf(container).restTotalSec, 90);
  });

  test('12시간 넘게 기록이 없는 운동은 마치고 새 운동을 시작한다', () async {
    // given: 13시간 전에 시작해 그때 마지막으로 기록한 운동
    final now = t0.add(const Duration(hours: 13));
    final container = containerOf(now: now);
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('old'));
    await store.saveSet(set('o1', 'old', exerciseId: bench.id));

    // when
    await open(container);

    // then: 옛 운동은 마지막 기록 시각에 끝나고, 화면은 새 세션이다
    final old = await store.findSession('old');
    expect(
      (old?.endedAt, stateOf(container).session.clientId == 'old'),
      (t0, false),
    );
  });
}
