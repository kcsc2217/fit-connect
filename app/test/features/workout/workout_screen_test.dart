import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/app.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_controller.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/presentation/exercise_thumb.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fixtures.dart';
import '../../support/memory_token_storage.dart';
import '../../support/test_app.dart';
import '../../support/workout_data.dart';
import '../../support/workout_db.dart';

/// 로그인(회원 1, ACTIVE)된 앱의 협력 객체. 종목 사전과 동기화는 성공한다.
/// [seed]로 앱을 띄우기 전에 기기 DB에 기록을 넣는다.
Future<TestDeps> appDeps({
  Future<void> Function(WorkoutStore store)? seed,
  bool exercisesOffline = false,
  bool syncOffline = false,
  DateTime Function()? clock,
}) async {
  final db = await memoryWorkoutDb();
  final store = WorkoutStore(() async => db);
  await store.claimOwner(1);
  if (seed != null) await seed(store);
  final deps = TestDeps(
    storage: MemoryTokenStorage(tokens(jwt(1), 'r')),
    openWorkoutDb: () async => db,
    clock: clock,
    // 연결 실패가 계속되면 첫 재시도 간격에서 멈춰 둔다 (끝없이 다시 시도하지 않게).
    // 0번: 앱이 Active가 될 때의 디바운스, 1번: 운동 시작 뒤 디바운스, 2번: 첫 재시도 간격
    delay: syncOffline ? FakeDelay(hangFrom: 2) : null,
  );
  deps.adapter.on('GET', mePath, (_) => FakeResponse(200, meJson()));
  deps.adapter.on('GET', exercisesPath, (req) {
    if (exercisesOffline) throw offline(req);
    return FakeResponse(200, exercisesJson());
  });
  deps.adapter.on('POST', syncPath, (req) {
    if (syncOffline) throw offline(req);
    return syncResults(req);
  });
  return deps;
}

/// [appDeps]로 앱을 띄운다
Future<TestDeps> activeApp(
  WidgetTester tester, {
  Future<void> Function(WorkoutStore store)? seed,
  bool exercisesOffline = false,
  bool syncOffline = false,
  DateTime Function()? clock,
}) async {
  final deps = await appDeps(
    seed: seed,
    exercisesOffline: exercisesOffline,
    syncOffline: syncOffline,
    clock: clock,
  );
  await pumpTestApp(tester, deps);
  return deps;
}

/// 이틀 전 벤치프레스 60kg × 10회 (전송 완료된 기록)
Future<void> benchHistory(WorkoutStore store) async {
  final past = t0.subtract(const Duration(days: 2));
  await store.saveSession(
    session(
      'past',
      startedAt: past,
      syncState: SyncState.synced,
    ).copyEnded(past),
  );
  await store.saveSet(
    set(
      'past-1',
      'past',
      weightKg: '60',
      reps: 10,
      performedAt: past,
      syncState: SyncState.synced,
    ),
  );
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// 운동 시작 → 종목 고르기에서 [name]을 고른다
Future<void> startWith(WidgetTester tester, String name) async {
  await tapText(tester, '운동 시작');
  await tapText(tester, name);
}

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TrainerSsaemApp)));

Finder checkedIn(int row) => find.descendant(
  of: find.byKey(Key('check-$row')),
  matching: find.byIcon(Icons.check_rounded),
);

void main() {
  testWidgets('오늘 탭에서 운동 시작을 누르면 종목 고르기가 뜬다', (tester) async {
    // given
    await activeApp(tester);

    // when
    await tapText(tester, '운동 시작');

    // then
    expect(find.text('종목 고르기'), findsOneWidget);
  });

  testWidgets('오늘 탭에 끝내지 않은 운동이 있으면 이어서 기록하기를 보여 준다', (tester) async {
    // given: 끝내지 않은 세션이 있다
    final deps = await appDeps(
      seed: (store) => store.saveSession(session('open')),
    );

    // when
    await pumpTestApp(tester, deps);

    // then
    expect(find.text('이어서 기록하기'), findsOneWidget);
  });

  testWidgets('종목 고르기에서 이름으로 검색하고 부위로 거른다', (tester) async {
    // given
    await activeApp(tester);
    await tapText(tester, '운동 시작');

    // when: 가슴만 보고, 그중 "푸시"로 검색
    await tapText(tester, '가슴');
    await tester.enterText(find.byKey(const Key('exercise-search')), '푸시');
    await tester.pumpAndSettle();

    // then
    final shown = allExercises
        .where((e) => find.text(e.nameKo).evaluate().isNotEmpty)
        .map((e) => e.nameKo)
        .join(',');
    expect(shown, '푸시업');
  });

  testWidgets('종목 고르기 목록에 종목마다 사진이 보인다', (tester) async {
    // given
    await activeApp(tester);

    // when
    await tapText(tester, '운동 시작');

    // then
    final thumbs = tester
        .widgetList<ExerciseThumb>(find.byType(ExerciseThumb))
        .map((t) => t.code)
        .join(',');
    expect(thumbs, allExercises.map((e) => e.code).join(','));
  });

  testWidgets('기록 화면에 지금 종목의 사진이 보인다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);

    // when
    await startWith(tester, '벤치프레스');

    // then
    expect(
      find.byWidgetPredicate((w) => w is ExerciseThumb && w.code == bench.code),
      findsOneWidget,
    );
  });

  testWidgets('종목 사전을 받지 못하고 저장본도 없으면 안내와 다시 시도를 보여 준다', (tester) async {
    // given
    await activeApp(tester, exercisesOffline: true);

    // when
    await tapText(tester, '운동 시작');

    // then
    expect(
      (
        find.text('종목을 불러오지 못했어요').evaluate().length,
        find.text('다시 시도').evaluate().length,
      ),
      (1, 1),
    );
  });

  testWidgets('종목을 고르면 기록 화면에 세트 줄이 보이고 체크하면 완료로 바뀐다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');

    // when
    await tester.tap(find.byKey(const Key('check-0')));
    await tester.pumpAndSettle();

    // then
    expect(checkedIn(0), findsOneWidget);
  });

  testWidgets('체크하면 휴식 타이머가 종목 휴식 시간부터 센다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');

    // when: 시계는 멈춰 있고, 체크 뒤 전송 요청이 끝나도록 1초를 흘려보낸다
    await tester.tap(find.byKey(const Key('check-0')));
    await tester.pump(const Duration(seconds: 1));

    // then: 벤치프레스 휴식 90초
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('휴식 시간이 지나면 타이머가 닫힌다', (tester) async {
    // given: 체크해서 90초 휴식이 시작됐다
    final clock = MutableClock(t0);
    await activeApp(tester, seed: benchHistory, clock: clock.call);
    await startWith(tester, '벤치프레스');
    await tester.tap(find.byKey(const Key('check-0')));
    await tester.pump();

    // when: 91초가 지난다
    clock.advance(const Duration(seconds: 91));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    // then
    expect(find.byKey(const Key('rest-timer')), findsNothing);
  });

  testWidgets('휴식 건너뛰기를 누르면 타이머가 닫힌다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');
    await tester.tap(find.byKey(const Key('check-0')));
    await tester.pump();

    // when
    await tester.tap(find.text('건너뛰기'));
    await tester.pumpAndSettle();

    // then
    expect(find.byKey(const Key('rest-timer')), findsNothing);
  });

  testWidgets('전송이 연결 실패로 밀려 있으면 연결 끊김 안내와 대기 수를 보여 준다', (tester) async {
    // given
    await activeApp(tester, syncOffline: true);

    // when: 운동을 시작한다 (세션 1건이 전송을 기다린다)
    await startWith(tester, '벤치프레스');

    // then
    expect(find.textContaining('지금 1개가 전송을 기다리고 있어요'), findsOneWidget);
  });

  testWidgets('닫기를 누르면 운동을 끝내지 않고 오늘 탭으로 돌아간다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');

    // when
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();

    // then
    expect(find.text('이어서 기록하기'), findsOneWidget);
  });

  testWidgets('운동 마치기를 누르면 완료 화면을 보여 주고 완료를 누르면 오늘 탭으로 돌아간다', (tester) async {
    // given
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');
    await tester.tap(find.byKey(const Key('check-0')));
    await tester.pumpAndSettle();
    await tapText(tester, '운동 마치기');
    final doneShown = find.text('오늘 운동 끝!').evaluate().isNotEmpty;

    // when
    await tapText(tester, '완료');

    // then: 완료 화면을 거쳐 오늘 탭으로, 끝낸 운동은 이어서 하지 않는다
    final active = await containerOf(tester)
        .read(workoutStoreProvider)
        .activeSession();
    expect(
      (doneShown, find.text('운동 시작').evaluate().length, active),
      (true, 1, null),
    );
  });

  testWidgets('입력 중에 위 줄을 지워도 입력하던 칸의 키패드가 내려가지 않는다', (tester) async {
    // given: 세트 2개, 둘째 줄 무게 칸을 고치는 중
    await activeApp(tester, seed: benchHistory);
    await startWith(tester, '벤치프레스');
    await tapText(tester, '세트 추가');
    final rows = containerOf(tester)
        .read(workoutSessionControllerProvider)
        .requireValue
        .currentExercise!
        .rows;
    await tester.showKeyboard(find.byKey(ValueKey('weight-${rows[1].key}')));
    await tester.pump();

    // when: 첫째 줄을 밀어서 지운다
    await tester.drag(
      find.byKey(ValueKey('row-${rows[0].key}')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();

    // then
    final focused = find.byWidgetPredicate(
      (w) => w is EditableText && w.focusNode.hasFocus,
    );
    expect(focused, findsOneWidget);
  });
}
