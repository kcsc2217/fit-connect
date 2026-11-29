import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';

void main() {
  /// 회원 1로 로그인한 상태
  TestDeps loggedIn([int userId = 1]) =>
      TestDeps(storage: MemoryTokenStorage(tokens(jwt(userId), 'r')));

  /// 전송 예약 → 끝날 때까지 기다림
  Future<void> syncNow(ProviderContainer container) async {
    final engine = container.read(syncEngineProvider)..schedule();
    await engine.idle;
  }

  /// 기기 주인을 회원 1로 정해 둔다
  Future<WorkoutStore> storeOf(ProviderContainer container) async {
    final store = container.read(workoutStoreProvider);
    await store.claimOwner(1);
    return store;
  }

  test('전송 대기 세션과 세트를 보내고 APPLIED와 IGNORED는 전송 완료가 된다', () async {
    // given
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (req) => syncResults(req, overrides: {'s-1': ('IGNORED', null)}),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));
    await store.saveSet(set('s-1', 's'));

    // when
    await syncNow(container);

    // then
    expect(
      (
        (await store.findSession('s'))?.syncState,
        (await store.findSet('s-1'))?.syncState,
      ),
      (SyncState.synced, SyncState.synced),
    );
  });

  test('100건이 넘으면 나눠서 보내고 묶음마다 세션을 세트보다 먼저 담는다', () async {
    // given: 세션 2개 + 세트 110개 = 112건
    final deps = loggedIn();
    final bodies = <Map<String, dynamic>>[];
    deps.adapter.on('POST', syncPath, (req) {
      bodies.add(syncBodyOf(req));
      return syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('a'));
    await store.saveSession(session('b'));
    for (var i = 0; i < 110; i++) {
      await store.saveSet(set('set-$i', i < 60 ? 'a' : 'b', setOrder: i));
    }

    // when
    await syncNow(container);

    // then
    String shape(Map<String, dynamic> b) =>
        '${(b['sessions'] as List<dynamic>).length}+${(b['sets'] as List<dynamic>).length}';
    expect(bodies.map(shape).join(' / '), '2+98 / 0+12');
  });

  test('보내는 동안 고친 세트는 응답이 와도 전송 대기로 남는다', () async {
    // given: 요청이 서버에 가 있는 동안 사용자가 무게를 고친다
    final deps = loggedIn();
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s', syncState: SyncState.synced));
    await store.saveSet(set('s-1', 's', weightKg: '60'));
    deps.adapter.on('POST', syncPath, (req) async {
      await store.saveSet(
        set(
          's-1',
          's',
          weightKg: '62.5',
          updatedAt: t0.add(const Duration(seconds: 5)),
        ),
      );
      return syncResults(req);
    });

    // when
    await syncNow(container);

    // then
    final saved = await store.findSet('s-1');
    expect((saved?.weightKg, saved?.syncState), ('62.5', SyncState.pending));
  });

  test('값 오류로 실패한 항목은 실패로 표시하고 다시 보내지 않는다', () async {
    // given
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (req) =>
          syncResults(req, overrides: {'s-1': ('FAILED', 'INVALID_VALUE')}),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s', syncState: SyncState.synced));
    await store.saveSet(set('s-1', 's'));
    await syncNow(container);

    // when: 다시 전송해 본다
    await syncNow(container);

    // then
    final saved = await store.findSet('s-1');
    expect(
      (
        saved?.syncState,
        saved?.failReason,
        deps.adapter.count('POST', syncPath),
      ),
      (SyncState.failed, 'INVALID_VALUE', 1),
    );
  });

  test('세션을 못 찾아 실패한 세트는 전송 대기로 남아 다음에 다시 보낸다', () async {
    // given: 처음에는 서버가 세션을 못 찾는다
    final deps = loggedIn();
    var calls = 0;
    deps.adapter.on('POST', syncPath, (req) {
      calls++;
      return calls == 1
          ? syncResults(
              req,
              overrides: {'s-1': ('FAILED', 'SESSION_NOT_FOUND')},
            )
          : syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s', syncState: SyncState.synced));
    await store.saveSet(set('s-1', 's'));
    await syncNow(container);

    // when
    await syncNow(container);

    // then
    expect(
      (calls, (await store.findSet('s-1'))?.syncState),
      (2, SyncState.synced),
    );
  });

  test('연결이 끊기면 전송 대기를 유지하고 2초 4초로 간격을 늘려 다시 시도한다', () async {
    // given: 두 번 연결 실패 후 연결됨
    final deps = loggedIn();
    var calls = 0;
    deps.adapter.on('POST', syncPath, (req) {
      calls++;
      if (calls <= 2) throw offline(req);
      return syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));

    // when
    await syncNow(container);

    // then: 디바운스 2초 → 실패 → 2초 → 실패 → 4초 → 성공
    expect(
      (deps.delay.seconds, (await store.findSession('s'))?.syncState),
      ('2,2,4', SyncState.synced),
    );
  });

  test('서버가 SYNC_BUSY면 다시 시도한다', () async {
    // given
    final deps = loggedIn();
    var calls = 0;
    deps.adapter.on('POST', syncPath, (req) {
      calls++;
      return calls == 1
          ? FakeResponse.problem(503, 'SYNC_BUSY')
          : syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));

    // when
    await syncNow(container);

    // then
    expect(
      (calls, (await store.findSession('s'))?.syncState),
      (2, SyncState.synced),
    );
  });

  test('보내는 중에 또 예약해도 동시에 두 번 보내지 않고 끝난 뒤 한 번 더 보낸다', () async {
    // given: 첫 요청이 서버에 머무는 동안 새 기록이 생기고 다시 예약된다
    final deps = loggedIn();
    var inFlight = 0;
    var maxInFlight = 0;
    final firstArrived = Completer<void>();
    final release = Completer<void>();
    deps.adapter.on('POST', syncPath, (req) async {
      inFlight++;
      maxInFlight = inFlight > maxInFlight ? inFlight : maxInFlight;
      if (!firstArrived.isCompleted) {
        firstArrived.complete();
        await release.future;
      }
      inFlight--;
      return syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));
    final engine = container.read(syncEngineProvider)..schedule();
    await firstArrived.future;

    // when
    await store.saveSession(session('s2'));
    engine.schedule();
    release.complete();
    await engine.idle;

    // then
    expect(
      (
        maxInFlight,
        deps.adapter.count('POST', syncPath),
        (await store.findSession('s2'))?.syncState,
      ),
      (1, 2, SyncState.synced),
    );
  });

  test('세션이 만료되면 다시 시도하지 않는다', () async {
    // given
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (_) => FakeResponse.problem(401, 'UNAUTHORIZED'),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));

    // when
    await syncNow(container);

    // then: 디바운스만 기다리고 재시도 간격은 없다
    expect(
      (
        deps.adapter.count('POST', syncPath),
        deps.delay.seconds,
        (await store.findSession('s'))?.syncState,
      ),
      (1, '2', SyncState.pending),
    );
  });

  test('묶음 형식 오류(400)면 그 묶음 항목을 실패로 표시해 계속 다시 보내지 않는다', () async {
    // given
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (_) => FakeResponse.problem(400, 'INVALID_INPUT'),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));

    // when
    await syncNow(container);

    // then
    expect(
      (
        deps.adapter.count('POST', syncPath),
        (await store.findSession('s'))?.syncState,
      ),
      (1, SyncState.failed),
    );
  });

  test('다른 회원으로 로그인하면 이전 회원의 기기 기록을 지우고 보내지 않는다', () async {
    // given: 기기 기록의 주인은 회원 1, 지금 로그인은 회원 2
    final deps = loggedIn(2);
    deps.adapter.on('POST', syncPath, (req) => syncResults(req));
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));
    await store.saveSet(set('s-1', 's'));

    // when
    await syncNow(container);

    // then
    expect(
      (
        deps.adapter.count('POST', syncPath),
        await store.findSession('s'),
        await store.ownerUserId(),
      ),
      (0, null, 2),
    );
  });

  test('숫자로 바꿀 수 없는 세트는 실패로 표시하고 나머지는 보낸다', () async {
    // given: 기기에 잘못된 RPE('')가 들어간 세트와 정상 세트
    final deps = loggedIn();
    deps.adapter.on('POST', syncPath, (req) => syncResults(req));
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s', syncState: SyncState.synced));
    final broken = set('bad', 's');
    await store.saveSet(
      LocalSet(
        clientId: broken.clientId,
        sessionClientId: broken.sessionClientId,
        exerciseId: broken.exerciseId,
        exerciseOrder: broken.exerciseOrder,
        setOrder: broken.setOrder,
        weightKg: broken.weightKg,
        reps: broken.reps,
        rpe: '',
        completed: broken.completed,
        performedAt: broken.performedAt,
        clientUpdatedAt: broken.clientUpdatedAt,
      ),
    );
    await store.saveSet(set('good', 's', setOrder: 1));

    // when
    await syncNow(container);

    // then
    final bad = await store.findSet('bad');
    expect(
      (
        bad?.syncState,
        bad?.failReason,
        (await store.findSet('good'))?.syncState,
      ),
      (SyncState.failed, 'INVALID_VALUE', SyncState.synced),
    );
  });

  test('서버가 403이면 다시 시도하지 않는다', () async {
    // given: 기록할 수 없는 회원 (탈퇴 등)
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (_) => FakeResponse.problem(403, 'FORBIDDEN'),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));

    // when
    await syncNow(container);

    // then: 디바운스만 기다리고 재시도 간격은 없다
    expect(
      (
        deps.adapter.count('POST', syncPath),
        deps.delay.seconds,
        (await store.findSession('s'))?.syncState,
      ),
      (1, '2', SyncState.pending),
    );
  });

  test('세션이 실패로 표시된 세트가 세션을 못 찾으면 실패로 표시한다', () async {
    // given: 세션은 값 오류로 이미 실패. 그 세트는 서버에서 영원히 세션을 못 찾는다
    final deps = loggedIn();
    deps.adapter.on(
      'POST',
      syncPath,
      (req) =>
          syncResults(req, overrides: {'s-1': ('FAILED', 'SESSION_NOT_FOUND')}),
    );
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s', syncState: SyncState.failed));
    await store.saveSet(set('s-1', 's'));

    // when
    await syncNow(container);

    // then
    final saved = await store.findSet('s-1');
    expect(
      (saved?.syncState, saved?.failReason),
      (SyncState.failed, 'SESSION_NOT_FOUND'),
    );
  });

  test('연결 실패로 다시 시도하는 동안 오프라인이고 전송에 성공하면 풀린다', () async {
    // given: 한 번 연결 실패 후 연결됨
    final deps = loggedIn();
    var calls = 0;
    deps.adapter.on('POST', syncPath, (req) {
      calls++;
      if (calls == 1) throw offline(req);
      return syncResults(req);
    });
    final container = deps.container();
    final store = await storeOf(container);
    await store.saveSession(session('s'));
    final engine = container.read(syncEngineProvider);
    final seen = <bool>[];
    engine.offlineChanges.listen(seen.add);

    // when
    engine.schedule();
    await engine.idle;

    // then
    expect((seen.join(','), engine.offline), ('true,false', false));
  });
}
