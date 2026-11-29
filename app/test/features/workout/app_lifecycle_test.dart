import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';

void main() {
  testWidgets('앱이 다시 앞으로 오면 전송을 시도한다', (tester) async {
    // given: 로그인된 상태로 앱이 떠 있다
    final engine = CountingSyncEngine();
    final deps = TestDeps(
      storage: MemoryTokenStorage(tokens(jwt(1), 'r')),
      extraOverrides: [syncEngineProvider.overrideWithValue(engine)],
    );
    deps.adapter.on('GET', mePath, (_) => FakeResponse(200, meJson()));
    await pumpTestApp(tester, deps);
    final before = engine.scheduled;

    // when: 백그라운드로 갔다가 돌아온다
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    // then
    expect(engine.scheduled - before, 1);
  });
}
