# 013 앱 운동 기록 화면 구현 계획

- 명세: docs/specs/workout-logging.md (확정 2026-11-24), 디자인: docs/design/trainer-ssaem-prototype.html `session()`·완료 시트
- 크기: L의 일부 (운동 기록 3/3. 011 서버, 012 기기 저장소·전송 위에 화면)
- 상태: 승인됨 (2026-11-29)
- 브랜치: `feat/workout-logging-screens` (`feat/workout-logging-app`에서 분기. 012 머지 후 main 기준으로 맞춘다)

## 한눈에 보기

012에서 만든 기록기·전송 엔진 위에 **실제로 누르는 화면**을 붙인다. 사용 흐름:

1. **오늘 탭**에서 "운동 시작"을 누른다. 끝내지 않은 운동이 있으면 "이어서 기록하기"가 대신 보인다.
2. **종목 고르기**: 이름 검색, 부위 필터(가슴·등·어깨·하체·팔·코어)로 종목을 고른다. 서버에 연결이 안 돼도 휴대폰에 저장된 종목 사전으로 고른다.
3. **기록 화면**: 종목 이름, 큰 무게, 세트 줄(번호·무게·횟수·체크).
   - 세트 줄은 지난 기록 값으로 미리 채워져 있다. 다를 때만 고치고, 오른쪽 체크를 누르면 완료로 기록된다.
   - 체크하면 그 종목의 휴식 시간(예: 90초) 타이머가 뜬다. 건너뛸 수 있다.
   - 세트 추가, 밀어서 삭제, 체크 다시 눌러 완료 취소.
   - 위쪽 종목 칩으로 이 세션의 종목 사이를 오가고, "종목 추가"로 다음 종목을 고른다.
   - 연결이 끊겨 전송을 못 하고 있으면 "연결이 끊겼어요… 지금 N개가 전송을 기다리고 있어요" 안내.
4. **운동 마치기** → 완료 화면(세트 수, 운동 시간, 볼륨) → "완료"로 오늘 탭.

## Context

012로 기기 저장·자동 전송은 끝났지만 사용자가 기록할 화면이 없다. 명세의 앱 쪽 동작(운동 시작 → 종목 고르기 → 빠른 기록 → 휴식 타이머 → 마치기 → 완료 요약, 연결 끊김 안내)을 이번에 만든다. 화면은 012 계층(`WorkoutRecorder`, `ExerciseCatalog`, `pendingCountProvider`)만 부르고 DB·서버를 직접 다루지 않는다. 이걸로 운동 기록 L이 끝나고, 시뮬레이터에서 기록부터 서버 저장까지 한 번에 확인한다.

## 결정 (계획 승인으로 확정)

| 항목 | 결정 | 이유 |
| --- | --- | --- |
| 화면 위치 | 기록 화면은 탭 밖 전체 화면(`/workout`, 하단 탭 없음). 종목 고르기는 그 위에 `/workout/exercises` | 운동 중에는 탭이 필요 없다. 프로토타입도 탭 없이 닫기(X)만 |
| 세트 줄 입력 | 줄 안의 숫자 칸을 바로 고친다 (키패드). 값이 맞으면 즉시 기기에 저장 | "다를 때만 고친다"(FR-28)를 탭 수 최소로. 별도 팝업이 없다 |
| 빈 세트 줄 | 지난 기록이 없어 값이 비면 화면에만 있는 "초안 줄". 무게·횟수가 둘 다 맞게 들어가면 그때 저장 | 012 기록기는 형식이 맞는 값만 저장한다. 빈 값을 서버로 보내지 않는다 |
| 맨몸 종목 | 지난 기록이 없으면 무게를 0으로 채운다 | 무게 칸을 비워 둘 이유가 없다 |
| 휴식 타이머 | 끝나는 시각(`clockProvider` 기준)을 저장하고 1초마다 다시 계산 | 앱이 백그라운드에 갔다 와도 남은 시간이 맞다 |
| 연결 끊김 안내 | 전송 엔진이 연결 실패로 다시 시도 중일 때만 표시 (`syncOfflineProvider`, 012 엔진에 상태 하나 추가) | 대기 수만 보면 세트마다 2초씩 안내가 깜빡인다 |
| 닫기(X) | 세션을 끝내지 않고 오늘 탭으로. 오늘 탭에 "이어서 기록하기" | 실수로 닫아도 기록이 남는다 (명세 "앱을 꺼도 유지") |
| 이어서 열기 | 기기의 끝나지 않은 최근 세션(지운 것 제외)을 그 세트들로 다시 그린다. 세트 없이 고르기만 한 종목은 복원하지 않는다 | 저장된 것만 기준 |

PR 표시·난이도 피드백은 명세대로 이번에 뺀다 (완료 화면에 넣지 않음).

## 접근

- **화면 상태는 `WorkoutSessionController`(AsyncNotifier) 하나가 가진다.** 세션, 종목 목록(순서), 종목별 세트 줄(저장된 세트 또는 초안), 지금 종목, 휴식 끝나는 시각, 완료 요약. 쓰기는 모두 `WorkoutRecorder`로, 다시 그릴 값은 기록기가 돌려준 값으로 바꾼다 (DB를 다시 읽지 않음).
- **화면은 컨트롤러 상태만 그린다.** 위젯 테스트는 앱 전체(`pumpTestApp`)를 띄우고, 컨트롤러 테스트는 012처럼 메모리 DB + `CountingSyncEngine`으로 돈다.
- **012 계층에 작은 추가 두 개.** `WorkoutStore.activeSession()`(이어서 열기), `SyncEngine`의 연결 끊김 상태 알림.
- 디자인은 기존 다크 + 라임 테마(`AppColors`, `AppCard`, `PrimaryButton`, `ChoiceChips`)를 쓴다.

## 변경 파일

| 파일 | 변경 | 내용 |
| --- | --- | --- |
| app/lib/features/workout/domain/workout_session_controller.dart | 신규 | 화면 상태와 동작 (시작·이어서, 종목 추가·선택, 세트 추가·수정·완료·삭제, 휴식, 마치기) |
| app/lib/features/workout/domain/workout_session_state.dart | 신규 | `WorkoutViewState`, `SessionExercise`, `SetRow`(저장된 세트 or 초안) |
| app/lib/features/workout/presentation/workout_screen.dart | 신규 | 기록 화면 (종목 칩, 큰 무게, 세트 줄, 세트 추가, 종목 추가, 마치기) |
| app/lib/features/workout/presentation/set_row_tile.dart | 신규 | 세트 줄 (번호·무게·횟수 칸·체크, 밀어서 삭제) |
| app/lib/features/workout/presentation/rest_timer_bar.dart | 신규 | 휴식 타이머 (남은 시간, 막대, 건너뛰기) |
| app/lib/features/workout/presentation/sync_notice.dart | 신규 | 연결 끊김·전송 대기 안내 |
| app/lib/features/workout/presentation/exercise_picker_screen.dart | 신규 | 종목 고르기 (검색, 부위 필터, 불러오기 실패 안내·다시 시도) |
| app/lib/features/workout/presentation/workout_done_view.dart | 신규 | 완료 화면 (세트·분·볼륨, 완료) |
| app/lib/features/workout/presentation/labels.dart | 신규 | 부위 이름(CHEST → 가슴 등) |
| app/lib/features/shell/main_shell.dart | 수정 | `TodayTab`: 운동 시작 / 이어서 기록하기, 전송 대기 수. "오늘의 운동 준비 중" 카드는 유지 |
| app/lib/router.dart | 수정 | `/workout`, `/workout/exercises` (루트 네비게이터, 탭 밖) |
| app/lib/features/workout/data/workout_store.dart | 수정 | `activeSession()` |
| app/lib/features/workout/domain/sync_engine.dart | 수정 | `offline` 상태 + 변경 알림, `syncOfflineProvider` |
| app/test/support/ (test_app.dart, workout_data.dart) | 수정 | 바꿀 수 있는 시계(`MutableClock`), 종목 픽스처 |
| app/test/features/workout/*_test.dart | 신규 | 아래 테스트 |
| CLAUDE.md, README.md | 수정 | 진행 상황, 앱 구조 |

## 데이터 변경

없음 (012 스키마 그대로). 끝나지 않은 세션 조회만 더한다:

```sql
SELECT * FROM sessions WHERE ended_at IS NULL AND deleted = 0 ORDER BY started_at DESC LIMIT 1
```

## API

새 호출 없음. 종목 사전은 012 `ExerciseCatalog.load()`, 기록 전송은 012 `SyncEngine`.

## 핵심 코드 스케치

### 화면 상태 (`workout_session_state.dart`)

```dart
/// 세트 줄 하나: 저장된 세트이거나, 값이 아직 비어 화면에만 있는 초안
class SetRow {
  final LocalSet? saved;        // null이면 초안
  final String weightText;      // 칸에 보이는 값 (고치는 중인 값 포함)
  final String repsText;
  final String? error;          // 범위 밖이면 문구
  bool get completed => saved?.completed ?? false;
}

class SessionExercise { final ExerciseItem item; final List<SetRow> rows; }

class WorkoutViewState {
  final LocalSession session;
  final List<SessionExercise> exercises;   // 고른 순서 = exercise_order
  final int current;                        // 지금 종목 (없으면 -1 → 종목 고르기로)
  final DateTime? restEndsAt;               // 휴식 끝나는 시각
  final SessionSummary? summary;            // 마치면 채움 → 완료 화면
}
```

### 컨트롤러 핵심 분기 (`workout_session_controller.dart`)

```dart
@override
Future<WorkoutViewState> build() async {
  // 끝나지 않은 세션이 있으면 이어서, 없으면 새로
  final active = await _store.activeSession();
  if (active == null) return WorkoutViewState.empty(await _recorder.startSession());
  final sets = (await _store.setsOfSession(active.clientId)).where((s) => !s.deleted);
  final byId = {for (final e in await _catalog.load()) e.id: e};
  return WorkoutViewState.resumed(active, groupByExerciseOrder(sets, byId));
}

/// 종목을 더한다. 기본값(FR-28)이 있으면 첫 세트를 바로 저장, 없으면 초안 줄
Future<void> addExercise(ExerciseItem item) async { ... _newRow(exerciseIndex) ... }

Future<SetRow> _newRow(int exIndex) async {
  final d = await _recorder.defaultsFor(sessionId, item.id);
  final weight = d.weightKg ?? (item.loadType == 'BODYWEIGHT' ? '0' : null);
  if (weight == null || d.reps == null) return SetRow.draft(weight ?? '', d.reps?.toString() ?? '');
  return SetRow.saved(await _recorder.addSet(..., weightKg: weight, reps: d.reps!));
}

/// 칸을 고침: 형식이 맞으면 저장(초안이면 addSet, 저장된 줄이면 updateSet), 아니면 오류 문구만
Future<void> editRow(int ex, int row, {String? weight, String? reps});

/// 체크: 완료로 바꾸면 휴식 시작(clock + default_rest_sec), 취소하면 휴식 닫기.
/// 초안 줄은 값이 맞아야 체크된다 (저장 후 완료)
Future<void> toggleComplete(int ex, int row);

Future<void> finish() async {
  await _recorder.finishSession(sessionId);
  state = AsyncData(s.copyWith(summary: await _recorder.summary(sessionId), restEndsAt: null));
}
```

화면 입력 검사는 012 기록기와 같은 규칙(무게 0~999.99 소수 둘째 자리, 횟수 1~999)을 한곳(`set_input.dart`의 함수)에 두고 기록기도 그 함수를 쓴다 (규칙이 두 군데로 갈리지 않게).

### 연결 끊김 상태 (`sync_engine.dart` 추가)

```dart
bool _offline = false;
final _offlineChanges = StreamController<bool>.broadcast();
bool get offline => _offline;
Stream<bool> get offlineChanges => _offlineChanges.stream;
// NetworkException·5xx로 retry하면 true, 한 번이라도 묶음이 성공하거나 보낼 것이 없으면 false
```

### 휴식 타이머

```dart
// 남은 시간 = restEndsAt - clock(). 1초 Timer로 다시 그리고, 0 이하면 컨트롤러가 restEndsAt을 지운다
```

## 정합성·동시성·멱등성

- 기록 쓰기는 012 기록기가 차례로 처리한다(`_serial`). 화면에서 빠르게 연달아 고쳐도 마지막 값이 남는다.
- 칸을 고칠 때마다 저장하지만 전송은 엔진이 2초 모아서 보내므로 요청이 몰리지 않는다.
- 초안 줄은 기기에 없으므로 닫으면 사라진다 (값이 없는 줄이라 잃을 기록이 없다).
- 이어서 열기는 기기 DB만 본다 (서버에서 내려받지 않음, 명세 범위).

## 실패·대체 경로

| 실패 | 동작 |
| --- | --- |
| 종목 사전 받기 실패 + 저장본 있음 | 저장본으로 고른다 (012) |
| 종목 사전 받기 실패 + 저장본 없음 | "종목을 불러오지 못했어요. 연결을 확인하고 다시 시도해 주세요" + 다시 시도 |
| 전송 연결 실패 (다시 시도 중) | 기록 화면·오늘 탭에 연결 끊김 안내 + 대기 수. 기록은 계속 된다 |
| 범위 밖 값 입력 | 칸 아래 오류 문구, 저장하지 않음 (이전 저장값 유지) |
| 기기 DB 오류 (예상하지 못한 오류) | 기록 화면에 "기록을 불러오지 못했어요" + 다시 시도 |

## 테스트 목록

규칙은 012와 같다 (Given-When-Then, 한글 이름, 메모리 DB, `FakeDelay`, 시계 고정·바꿀 수 있는 시계).

컨트롤러 (`workout_session_controller_test.dart`)
- [ ] 1. `끝내지 않은 세션이 없으면 새 세션을 만든다`
- [ ] 2. `끝내지 않은 세션이 있으면 그 세션의 세트를 종목별로 다시 연다` (지운 세트 제외, 종목 순서대로)
- [ ] 3. `종목을 더하면 지난 기록 값으로 첫 세트를 채워 저장한다`
- [ ] 4. `지난 기록이 없으면 빈 초안 줄을 만들고 저장하지 않는다`
- [ ] 5. `초안 줄에 무게와 횟수를 모두 넣으면 그때 세트로 저장한다`
- [ ] 6. `맨몸 종목은 지난 기록이 없으면 무게 0으로 채운다`
- [ ] 7. `세트를 추가하면 앞 세트 값으로 채운다`
- [ ] 8. `범위 밖 무게를 넣으면 저장하지 않고 오류 문구를 보여 준다`
- [ ] 9. `체크하면 완료로 저장하고 종목 휴식 시간만큼 휴식을 시작한다`
- [ ] 10. `완료된 세트를 다시 체크하면 완료를 취소하고 휴식을 닫는다`
- [ ] 11. `세트를 지우면 목록에서 빠지고 삭제 표시로 저장된다`
- [ ] 12. `운동을 마치면 종료 시각을 저장하고 요약을 채운다`

화면 (위젯, `workout_screen_test.dart`, `exercise_picker_test.dart`, `today_tab_test.dart`)
- [ ] 13. `오늘 탭에서 운동 시작을 누르면 종목 고르기가 뜬다`
- [ ] 14. `오늘 탭에 끝내지 않은 운동이 있으면 이어서 기록하기를 보여 준다`
- [ ] 15. `종목 고르기에서 이름으로 검색하고 부위로 거른다`
- [ ] 16. `종목 사전을 받지 못하고 저장본도 없으면 안내와 다시 시도를 보여 준다`
- [ ] 17. `종목을 고르면 기록 화면에 세트 줄이 보이고 체크하면 완료로 바뀐다`
- [ ] 18. `휴식 타이머는 남은 시간을 보여 주고 시간이 지나면 닫힌다`
- [ ] 19. `휴식 건너뛰기를 누르면 타이머가 닫힌다`
- [ ] 20. `전송이 연결 실패로 밀려 있으면 연결 끊김 안내와 대기 수를 보여 준다`
- [ ] 21. `닫기를 누르면 운동을 끝내지 않고 오늘 탭으로 돌아간다`
- [ ] 22. `운동 마치기를 누르면 완료 화면을 보여 주고 완료를 누르면 오늘 탭으로 돌아간다`

012 계층 추가 (`workout_store_test.dart`, `sync_engine_test.dart`)
- [ ] 23. `끝나지 않은 가장 최근 세션을 찾는다` (끝난 세션·지운 세션 제외)
- [ ] 24. `연결 실패로 다시 시도하는 동안 오프라인이고 전송에 성공하면 풀린다`

수동 확인 (시뮬레이터, 로컬 서버)
- 운동 시작 → 종목 2개 × 세트 3개 기록 → 마치기 → 서버 `workout_session`·`working_set` 행 확인
- 서버를 끈 채 기록 → 연결 끊김 안내·대기 수 확인 → 서버를 켜고 앱을 앞으로 → 대기 0, 서버 행 확인
- 앱을 강제 종료 후 다시 열기 → 이어서 기록하기

## 작업 순서

1. `feat/workout-logging-app`에서 `feat/workout-logging-screens` 브랜치 → 계획 문서 커밋
2. 시그니처(상태, 컨트롤러, 화면 뼈대, `activeSession`, 엔진 offline) → 테스트 1~24 → 실패 확인 → 보고
3. 구현: 012 추가 → 컨트롤러 → 종목 고르기 → 기록 화면(세트 줄·휴식·안내) → 완료 화면 → 오늘 탭·라우터
4. 시뮬레이터 수동 확인 (위 3가지)
5. `/review-change` → 반영 → 커밋 → ai-log에 운동 기록(011~013) 한 줄. push·PR은 사용자

## 확인 필요

- 위 "결정" 표 (특히 세트 줄을 줄 안에서 바로 고치는 방식, 탭 밖 전체 화면). 바꾸려면 승인 전에 알려 주세요

## 변경 이력
- 2026-11-29: 승인. 계획대로 확정 (세트 줄 안에서 바로 고치기, 탭 밖 전체 화면)
- 2026-11-29: 구현 중 바뀐 점
  - 줄마다 바뀌지 않는 이름표(`SetRow.key`)를 둔다. 초안이 저장돼도 이름표가 같아서 입력 중인 칸의 포커스가 풀리지 않는다.
  - 오늘 탭 제목은 "오늘의 운동"을 그대로 둔다 (기존 라우터 테스트가 이 제목으로 오늘 탭을 찾는다).
  - 시뮬레이터 확인: 기록 → 서버 `workout_session`·`workout_set` 행, 서버를 끈 채 기록 → 연결 끊김 안내 → 서버를 켜자 1분 안에 자동 전송, 강제 종료 → 이어서 기록하기.
- 2026-11-29: 리뷰 지적 9건 + 시뮬레이터에서 본 불편 2건 반영 (테스트 24 → 34개)
  1. 종목마다 저장된 종목 순서(`SessionExercise.exerciseOrder`)를 들고 있다. 목록 위치로 순서를 쓰면, 세트 없이 고른 종목이 빠진 채 이어서 열 때 같은 종목이 두 순서로 갈렸다. 새 종목은 "쓴 가장 큰 순서 + 1".
  2. 줄 동작(`editRow`·`toggleComplete`·`deleteRow`)은 목록 위치가 아니라 줄 이름표로 줄을 찾는다. `addSet`은 누른 순간의 종목을 기억한다. 처리 전에 다른 종목 칩을 눌러도 원래 종목에 반영된다.
  3. 이어서 열 때 종목 이름은 기기 저장본으로 먼저 찾고, 모르는 종목이 있을 때만 서버에서 받는다.
  4. 입력칸 이름표를 줄 번호가 아니라 줄 이름표 기준으로 (위 줄을 지워도 키패드가 내려가지 않음).
  5. 화면을 떠난 뒤 차례가 온 동작은 건너뛰고, 상태 반영 전에 `ref.mounted`를 본다. 마치기는 누른 순간 기록기·세션을 잡아 두어 화면을 떠나도 끝까지 저장한다.
  6. 휴식 길이(`restTotalSec`)를 휴식을 시작할 때 상태에 저장한다 (다른 종목으로 가도 막대가 맞다).
  7. 마지막 기록에서 12시간이 지난 운동은 이어서 열지 않고 마지막 기록 시각으로 자동으로 마친다 (`WorkoutRecorder.closeStaleSessions`, `activeSession(activeSince:)`). 명세 "앱: 운동 기록" 7에 추가.
  8. CLAUDE.md·README 진행 상황 갱신.
  9. 테스트 구간 정리: "이어서 기록하기"는 given(기기 기록)·when(앱 띄우기)으로, 휴식 타이머는 "처음 1:30"과 "지나면 닫힘" 두 테스트로 나눴다.
  - 시뮬레이터 불편: 단위(kg·회)는 칸이 비어도 보이게(`suffixIcon`), 숫자 키패드는 빈 곳을 누르거나 목록을 끌면 닫힌다 (온보딩과 같은 방식).
