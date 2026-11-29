import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/data/workout_database.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_recorder.dart';

import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';

void main() {
  test('전송 대기 수는 기록하면 늘고 전송이 끝나면 준다', () async {
    // given
    final deps = TestDeps(storage: MemoryTokenStorage(tokens(jwt(1), 'r')));
    deps.adapter.on('POST', syncPath, (req) => syncResults(req));
    final container = deps.container();
    final seen = <int>[];
    container.listen(pendingCountProvider, (_, next) {
      final value = next.value;
      if (value != null && (seen.isEmpty || seen.last != value)) {
        seen.add(value);
      }
    }, fireImmediately: true);
    await container.read(pendingCountProvider.future);

    // when: 운동 시작(기록) → 자동 전송
    await container.read(workoutRecorderProvider).startSession();
    await container.read(syncEngineProvider).idle;
    await pumpEventQueue();

    // then
    expect(seen.join(','), '0,1,0');
  });

  test('시각은 UTC 마이크로초로 저장되고 보낼 때 같은 값이 나간다', () async {
    // given: 한국은 25일, UTC는 24일인 시각 (마이크로초까지)
    final startedAt = DateTime.utc(2026, 11, 24, 15, 30, 0, 123, 456);
    final deps = TestDeps(storage: MemoryTokenStorage(tokens(jwt(1), 'r')));
    final bodies = <Map<String, dynamic>>[];
    deps.adapter.on('POST', syncPath, (req) {
      bodies.add(syncBodyOf(req));
      return syncResults(req);
    });
    final container = deps.container();
    final store = container.read(workoutStoreProvider);
    await store.claimOwner(1);
    await store.saveSession(session('s', startedAt: startedAt));

    // when
    await _syncNow(container);

    // then: DB 원본 값(정수)과 서버로 나간 값
    final db = await container.read(workoutDatabaseProvider);
    final raw = (await db.rawQuery(
      'SELECT started_at FROM sessions WHERE client_id = ?',
      ['s'],
    )).single['started_at'];
    final sent =
        (bodies.single['sessions'] as List<dynamic>).single
            as Map<String, dynamic>;
    expect(
      (raw, sent['startedAt']),
      (startedAt.microsecondsSinceEpoch, '2026-11-24T15:30:00.123456Z'),
    );
  });

  test('끝나지 않은 가장 최근 세션을 찾는다', () async {
    // given: 가장 최근은 끝난 세션, 그다음은 지운 세션, 그다음이 끝나지 않은 세션 둘
    final container = TestDeps().container();
    final store = container.read(workoutStoreProvider);
    DateTime hoursAgo(int h) => t0.subtract(Duration(hours: h));
    await store.saveSession(
      session('ended', startedAt: hoursAgo(1)).copyEnded(t0),
    );
    await store.saveSession(
      session('gone', startedAt: hoursAgo(2), deleted: true),
    );
    await store.saveSession(session('open-new', startedAt: hoursAgo(3)));
    await store.saveSession(session('open-old', startedAt: hoursAgo(4)));

    // when
    final active = await store.activeSession();

    // then
    expect(active?.clientId, 'open-new');
  });

  test('마지막 기록이 기준 시각보다 오래된 세션은 이어서 열 세션으로 보지 않는다', () async {
    // given: 마지막 기록이 13시간 전인 끝나지 않은 세션
    final container = TestDeps().container();
    final store = container.read(workoutStoreProvider);
    await store.saveSession(session('stale'));
    await store.saveSet(set('s1', 'stale', updatedAt: t0));

    // when: 12시간 전을 기준으로 찾는다
    final active = await store.activeSession(
      activeSince: t0.add(const Duration(hours: 1)),
    );

    // then
    expect(active, isNull);
  });
}

Future<void> _syncNow(ProviderContainer container) async {
  final engine = container.read(syncEngineProvider)..schedule();
  await engine.idle;
}
