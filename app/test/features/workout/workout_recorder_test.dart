import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/data/workout_database.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_recorder.dart';

import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';
import '../../support/workout_db.dart';

import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database;

void main() {
  TestDeps deps({DateTime? now, Future<Database> Function()? openDb}) =>
      TestDeps(
        storage: MemoryTokenStorage(tokens(jwt(1), 'r')),
        now: now ?? t0,
        openWorkoutDb: openDb,
        extraOverrides: [
          syncEngineProvider.overrideWithValue(CountingSyncEngine()),
        ],
      );

  test('운동을 시작하면 전송 대기 세션이 기기에 저장된다', () async {
    // given
    final container = deps().container();
    final recorder = container.read(workoutRecorderProvider);

    // when
    final started = await recorder.startSession();

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSession(started.clientId);
    expect((saved?.startedAt, saved?.syncState), (t0, SyncState.pending));
  });

  test('세트 기본값은 같은 세션의 앞 세트 값이다', () async {
    // given: 지난 기록(50kg)보다 같은 세션의 앞 세트(60kg)가 먼저다
    final container = deps().container();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(
      session('old', startedAt: t0.subtract(const Duration(days: 2))),
    );
    await store.saveSet(
      set(
        'old-1',
        'old',
        weightKg: '50',
        reps: 8,
        performedAt: t0.subtract(const Duration(days: 2)),
      ),
    );
    final recorder = container.read(workoutRecorderProvider);
    final today = await recorder.startSession();
    await recorder.addSet(
      sessionClientId: today.clientId,
      exerciseId: 1,
      exerciseOrder: 0,
      setOrder: 0,
      weightKg: '60',
      reps: 10,
      completed: true,
    );

    // when
    final defaults = await recorder.defaultsFor(today.clientId, 1);

    // then
    expect((defaults.weightKg, defaults.reps), ('60', 10));
  });

  test('세션에 앞 세트가 없으면 그 종목의 지난 기록을 기본값으로 쓴다', () async {
    // given: 가장 최근은 지운 세션의 세트(70kg), 그다음은 지운 세트(55kg), 그다음이 정상 기록(50kg)
    final container = deps().container();
    final store = container.read(workoutStoreProvider);
    DateTime daysAgo(int d) => t0.subtract(Duration(days: d));
    await store.saveSession(session('normal', startedAt: daysAgo(3)));
    await store.saveSet(
      set('n-1', 'normal', weightKg: '50', reps: 8, performedAt: daysAgo(3)),
    );
    await store.saveSet(
      set(
        'n-2',
        'normal',
        weightKg: '55',
        reps: 6,
        deleted: true,
        performedAt: daysAgo(2),
      ),
    );
    await store.saveSession(
      session('gone', startedAt: daysAgo(1), deleted: true),
    );
    await store.saveSet(
      set('g-1', 'gone', weightKg: '70', reps: 5, performedAt: daysAgo(1)),
    );
    final recorder = container.read(workoutRecorderProvider);
    final today = await recorder.startSession();

    // when
    final defaults = await recorder.defaultsFor(today.clientId, 1);

    // then
    expect((defaults.weightKg, defaults.reps), ('50', 8));
  });

  test('세트를 지우면 행은 남고 삭제 표시와 함께 전송 대기가 된다', () async {
    // given: 이미 전송된 세트
    final container = deps().container();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('s', syncState: SyncState.synced));
    await store.saveSet(
      set(
        's-1',
        's',
        updatedAt: t0.subtract(const Duration(minutes: 1)),
        syncState: SyncState.synced,
      ),
    );

    // when
    await container.read(workoutRecorderProvider).deleteSet('s-1');

    // then
    final saved = await store.findSet('s-1');
    expect(
      (saved?.deleted, saved?.syncState, saved?.clientUpdatedAt),
      (true, SyncState.pending, t0),
    );
  });

  test('같은 순간에 다시 고쳐도 수정 시각은 이전보다 커진다', () async {
    // given: 시계가 멈춰 있다 (같은 마이크로초)
    final container = deps().container();
    final recorder = container.read(workoutRecorderProvider);
    final started = await recorder.startSession();
    final added = await recorder.addSet(
      sessionClientId: started.clientId,
      exerciseId: 1,
      exerciseOrder: 0,
      setOrder: 0,
      weightKg: '60',
      reps: 10,
    );

    // when
    final updated = await recorder.updateSet(added.clientId, reps: 12);

    // then
    expect(
      updated.clientUpdatedAt.difference(added.clientUpdatedAt),
      const Duration(microseconds: 1),
    );
  });

  test('완료 요약은 완료되고 지우지 않은 세트만으로 세트 수와 볼륨을 계산한다', () async {
    // given: 완료 60×10, 완료 62.5×8, 미완료 70×5, 지운 완료 80×5
    final container = deps().container();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('s'));
    await store.saveSet(set('a', 's', weightKg: '60', reps: 10));
    await store.saveSet(set('b', 's', setOrder: 1, weightKg: '62.5', reps: 8));
    await store.saveSet(
      set('c', 's', setOrder: 2, weightKg: '70', reps: 5, completed: false),
    );
    await store.saveSet(
      set('d', 's', setOrder: 3, weightKg: '80', reps: 5, deleted: true),
    );

    // when
    final summary = await container.read(workoutRecorderProvider).summary('s');

    // then
    expect((summary.setCount, summary.volumeKg), (2, 1100.0));
  });

  test('DB를 다시 열어도 전송 대기 기록이 남아 있다', () async {
    // given: 파일 DB에 기록하고 닫는다 (앱 종료)
    final dir = await Directory.systemTemp.createTemp('workout_db');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/workout.db';
    final first = deps(openDb: () => openWorkoutDatabase(testDbFactory, path))
        .container();
    final started = await first.read(workoutRecorderProvider).startSession();
    await (await first.read(workoutDatabaseProvider)).close();

    // when: 다시 연다 (앱 재시작)
    final second = deps(openDb: () => openWorkoutDatabase(testDbFactory, path))
        .container();
    final count = await second.read(workoutStoreProvider).pendingCount();

    // then
    expect((count, started.syncState), (1, SyncState.pending));
  });

  test('무게 형식이 틀리면 기기에 저장하지 않고 예외를 던진다', () async {
    // given
    final container = deps().container();
    final recorder = container.read(workoutRecorderProvider);
    final started = await recorder.startSession();

    // when
    final adding = recorder.addSet(
      sessionClientId: started.clientId,
      exerciseId: 1,
      exerciseOrder: 0,
      setOrder: 0,
      weightKg: '62.5kg',
      reps: 10,
    );

    // then
    await expectLater(adding, throwsArgumentError);
    expect(
      await container
          .read(workoutStoreProvider)
          .setsOfSession(started.clientId),
      isEmpty,
    );
  });

  test('RPE를 지우면 빈 값으로 저장된다', () async {
    // given
    final container = deps().container();
    final recorder = container.read(workoutRecorderProvider);
    final started = await recorder.startSession();
    final added = await recorder.addSet(
      sessionClientId: started.clientId,
      exerciseId: 1,
      exerciseOrder: 0,
      setOrder: 0,
      weightKg: '60',
      reps: 10,
      rpe: '8',
    );

    // when
    await recorder.updateSet(added.clientId, clearRpe: true);

    // then
    expect(
      (await container.read(workoutStoreProvider).findSet(added.clientId))?.rpe,
      isNull,
    );
  });

  test('같은 세트를 기다리지 않고 두 번 고쳐도 두 변경이 모두 남는다', () async {
    // given
    final container = deps().container();
    final recorder = container.read(workoutRecorderProvider);
    final started = await recorder.startSession();
    final added = await recorder.addSet(
      sessionClientId: started.clientId,
      exerciseId: 1,
      exerciseOrder: 0,
      setOrder: 0,
      weightKg: '60',
      reps: 10,
    );

    // when: 무게 수정과 완료 체크가 거의 동시에 들어온다
    await Future.wait([
      recorder.updateSet(added.clientId, weightKg: '62.5'),
      recorder.updateSet(added.clientId, completed: true),
    ]);

    // then
    final saved = await container
        .read(workoutStoreProvider)
        .findSet(added.clientId);
    expect((saved?.weightKg, saved?.completed), ('62.5', true));
  });
}
