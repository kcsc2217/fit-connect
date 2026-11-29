# 012 앱 운동 기록: 기기 저장소·자동 전송·종목 사전 구현 계획

- 명세: docs/specs/workout-logging.md (확정 2026-11-24)
- 크기: L의 일부 (운동 기록 중 2/3. 1/3은 서버 011, 3/3은 013 기록 화면). 사용자 결정으로 앱을 둘로 나눔: 012 = 화면 없이 저장·전송 로직, 013 = 화면
- 상태: 승인됨 (2026-11-29)
- 브랜치: `feat/workout-logging-app` (main에서 분기, 011은 main에 머지됨)

## 한눈에 보기

012는 **화면 없이**, 앱 안에서 운동 기록을 저장하고 서버로 보내는 부분만 만든다. 화면은 013에서 붙인다.

예시: 지하 헬스장에서 벤치프레스 3세트를 기록한다.
1. 세트를 기록할 때마다 휴대폰 안 DB(SQLite)에 "아직 안 보냄"으로 저장한다. 인터넷이 없어도 기록은 남는다.
2. 기록하고 2초 뒤 서버(011 API)로 보내 본다. 인터넷이 없으면 2초, 4초, 8초… 최대 60초 간격으로 다시 시도한다.
3. 서버가 받았다고 답한 항목만 "보냄"으로 바꾼다. 보내는 사이에 사용자가 무게를 고쳤다면 "보냄"으로 바꾸지 않고 다음에 고친 값을 보낸다.
4. 앱을 껐다 켜도 "아직 안 보냄" 기록이 남아 있어서 다음에 보낸다.

만드는 부품은 4개다.

| 부품 | 하는 일 | 013 화면에서 쓰는 곳 |
| --- | --- | --- |
| 기기 DB | 세션·세트·종목 사전을 휴대폰에 저장 | (화면이 직접 쓰지 않음) |
| 기록기 `WorkoutRecorder` | 운동 시작, 세트 추가·수정·삭제, 마치기, 완료 요약, 세트 기본값(직전 세트나 지난 기록) | 기록 화면의 버튼 |
| 전송 엔진 `SyncEngine` | 모아서 보내기, 실패하면 다시 시도, 결과 반영, 한 번에 하나만 전송 | "전송 대기 n건" 표시 |
| 종목 사전 `ExerciseCatalog` | 서버 종목 목록을 받아 휴대폰에 저장, 오프라인이면 저장본 사용 | 종목 고르기 |

## Context

서버 011로 묶음 동기화 API가 생겼지만, 앱에는 기록을 기기에 먼저 쌓아 두고 연결될 때 보내는 부분이 없다. 명세의 핵심 요구사항("지하에서도 유실·중복 0건")은 화면이 아니라 이 저장·전송 계층이 지킨다. 그래서 화면(013)보다 먼저, 화면 없이 테스트로 검증 가능한 형태로 만든다. 013의 화면은 이 계층의 기능(운동 시작, 세트 추가·수정·삭제, 마치기, 요약, 전송 대기 수)만 부르면 된다.

## 결정 (계획 승인으로 확정)

| 항목 | 결정 | 이유 |
| --- | --- | --- |
| 로컬 DB | `sqflite` 2.4.6 (BSD-2), 테스트는 `sqflite_common_ffi` 2.4.7 (dev, BSD-2) | SQL을 직접 써서 코드 생성이 없다(Riverpod도 코드 생성 없이 씀). 테스트에서 PC의 실제 SQLite로 돌린다 |
| 연결 감지 | 넣지 않음 (`connectivity_plus` 없음) | 기록 직후·앱이 앞으로 올 때 보내고, 실패하면 2→4→8→…최대 60초 간격으로 다시 시도한다. 연결 회복 후 최대 1분 안에 올라간다 |
| client_id | `uuid` 4.6.0 (MIT)의 v4 | 검증된 생성기. Dart 기본 라이브러리에 없음 |

세 패키지 모두 받기 전에 버전·라이선스를 위 표대로 확인했다(pub.dev, 2주 이상 지난 버전).

## 접근

- **기능 폴더 `features/workout/`** (data·domain). 화면은 013에서 `presentation/`에 더한다.
- **기기 저장소가 기준이다.** 모든 기록은 먼저 SQLite에 쓰고 `sync_state = PENDING`으로 둔다. 전송은 그 뒤 일이고, 앱을 꺼도 PENDING이 남아 다음에 보낸다(유실 0).
- **기록 계층(`WorkoutRecorder`)과 전송 계층(`SyncEngine`)을 나눈다.** 기록은 "쓰고 → 전송 예약"만 하고, 전송 엔진이 언제·얼마나 보낼지 정한다. 013 화면은 기록 계층만 부른다.
- **보내는 동안 바뀐 항목은 완료로 바꾸지 않는다.** 보낼 때의 `client_updated_at`을 기억해 두고, 응답이 와도 그 값이 그대로일 때만 SYNCED로 바꾼다(`UPDATE … WHERE client_id = ? AND client_updated_at = ?`). 아니면 PENDING으로 남아 다음에 새 값이 간다.
- **한 번에 하나만 보낸다(single-flight).** 보내는 중에 또 예약되면 끝난 뒤 한 번 더 돈다. 서버는 회원별 락으로 막지만, 앱이 스스로 겹쳐 보내지 않는 것이 먼저다(011에서 본 "전송 계기 겹침" 대비).
- **시각은 마이크로초 UTC 정수로 저장한다.** 서버 `DATETIME(6)`과 같은 정밀도라, 같은 값을 다시 보내면 서버가 정확히 `IGNORED`로 본다. 수정 시각은 항상 이전보다 커지게 한다(같은 시각이면 +1µs).
- **기기 기록의 주인을 기억한다.** DB `meta`에 회원 id(access 토큰의 `sub`)를 적고, 다른 회원이 로그인하면 이전 회원의 기기 기록을 지운다. 지우지 않으면 앞 회원의 전송 대기 기록이 새 회원의 토큰으로 올라간다. 같은 회원이 다시 로그인하면 그대로 둔다.
- **지금 시각·대기 함수는 provider로 주입한다.** `clockProvider`(010)와 새 `syncDelayProvider`(기다리기)를 테스트에서 바꿔 끼워, 디바운스·재시도 간격을 실제로 기다리지 않고 검증한다.

## 변경 파일

| 파일 | 변경 | 내용 |
| --- | --- | --- |
| app/pubspec.yaml | 수정 | sqflite, uuid / dev: sqflite_common_ffi |
| app/lib/features/workout/domain/workout_models.dart | 신규 | `ExerciseItem`, `LocalSession`, `LocalSet`, `SyncState`(PENDING·SYNCED·FAILED), `SetDefaults`, `SessionSummary` |
| app/lib/features/workout/data/workout_database.dart | 신규 | DB 열기·스키마 v1(아래), `workoutDatabaseProvider` (테스트는 ffi 메모리 DB로 교체) |
| app/lib/features/workout/data/workout_store.dart | 신규 | SQL: 세션·세트 쓰기, 전송 대기 꺼내기, 결과 반영(보낸 수정 시각 비교), 지난 기록 조회, 종목 캐시, 주인 확인·초기화, 전송 대기 수 스트림 |
| app/lib/features/workout/data/workout_api.dart | 신규 | `POST /api/v1/workouts/sync`, `GET /api/v1/exercises` (`authDioProvider`, `toAppException`) |
| app/lib/features/workout/domain/workout_recorder.dart | 신규 | 운동 시작, 세트 추가(기본값)·수정·삭제, 마치기, 요약. 쓰기마다 전송 예약 |
| app/lib/features/workout/domain/sync_engine.dart | 신규 | 디바운스·single-flight·100건 묶음·결과 반영·재시도 간격 |
| app/lib/features/workout/domain/exercise_catalog.dart | 신규 | 종목 사전 받기 → 기기 저장, 오프라인이면 저장본 |
| app/lib/core/time/delay.dart | 신규 | `syncDelayProvider` (`Future<void> Function(Duration)`, 기본 `Future.delayed`) |
| app/lib/app.dart | 수정 | `AppLifecycleListener`로 앱이 앞으로 오면(`resumed`) 전송 예약, 로그인 상태가 Active가 되면 주인 확인 + 전송 예약 |
| app/test/support/ (test_app.dart, workout_db.dart, fixtures.dart) | 수정·신규 | ffi 메모리 DB, 즉시 끝나는 대기 함수(기다린 시간 기록), 동기화 응답 픽스처 |
| app/test/features/workout/*_test.dart | 신규 | 아래 테스트 |
| CLAUDE.md | 수정 | 앱 구조(workout 기능), 기기 저장소·전송 규칙 몇 줄 |

## 데이터 (기기 SQLite, 스키마 v1)

```sql
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);           -- owner_user_id
CREATE TABLE exercises (id INTEGER PRIMARY KEY, code TEXT NOT NULL, name_ko TEXT NOT NULL,
  body_part TEXT NOT NULL, load_type TEXT NOT NULL, default_rest_sec INTEGER NOT NULL);
CREATE TABLE sessions (client_id TEXT PRIMARY KEY, started_at INTEGER NOT NULL, ended_at INTEGER,
  condition_note TEXT, deleted INTEGER NOT NULL DEFAULT 0, client_updated_at INTEGER NOT NULL,
  sync_state TEXT NOT NULL, fail_reason TEXT);
CREATE TABLE sets (client_id TEXT PRIMARY KEY, session_client_id TEXT NOT NULL REFERENCES sessions(client_id),
  exercise_id INTEGER NOT NULL, exercise_order INTEGER NOT NULL, set_order INTEGER NOT NULL,
  weight_kg TEXT NOT NULL, reps INTEGER NOT NULL, rpe TEXT, completed INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0, performed_at INTEGER NOT NULL, client_updated_at INTEGER NOT NULL,
  sync_state TEXT NOT NULL, fail_reason TEXT);
CREATE INDEX idx_sets_session ON sets (session_client_id);
CREATE INDEX idx_sets_exercise ON sets (exercise_id, performed_at);   -- 지난 기록 기본값
CREATE INDEX idx_sets_sync ON sets (sync_state);
CREATE INDEX idx_sessions_sync ON sessions (sync_state);
```

- 시각: UTC 마이크로초 정수. 무게·RPE: 문자열 소수(`"62.5"`)로 저장해 실수 오차를 피하고, 보낼 때 JSON 숫자로.
- 스키마가 바뀌면 `onUpgrade`로 버전을 올린다(이번엔 v1).

## API (서버 011 그대로)

| 메서드 | 경로 | 앱이 하는 일 |
| --- | --- | --- |
| POST | /api/v1/workouts/sync | 결과별 처리: APPLIED·IGNORED → SYNCED(보낸 수정 시각과 같을 때만), FAILED(SESSION_NOT_FOUND) → PENDING 유지, 그 밖 FAILED → FAILED(다시 안 보냄, 로그) |
| GET | /api/v1/exercises | 기기 `exercises` 테이블을 통째로 바꾼다 |

전체 실패: 연결·500·`SYNC_BUSY` → 재시도 간격, `SessionExpired` → 멈춤(로그인 화면으로 가는 것은 인터셉터), 400 `INVALID_INPUT`(묶음 형식) → 그 묶음 항목을 FAILED로(같은 묶음을 영원히 다시 보내지 않게).

## 핵심 코드 스케치

### 전송 엔진 (`sync_engine.dart`)

```dart
class SyncEngine {
  Future<void>? _running;          // 지금 보내는 중
  bool _again = false;             // 보내는 중에 또 예약됨
  int _failures = 0;               // 연속 실패 횟수 → 재시도 간격

  /// 기록 직후·앱이 앞으로 올 때 부른다. 짧게(2초) 모아서 한 번에 보낸다
  void schedule() {
    if (_running != null) { _again = true; return; }
    _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    await _delay(debounce);
    do {
      _again = false;
      final outcome = await _sendAll();                       // PENDING이 없을 때까지 100건씩
      if (outcome == _Outcome.retry) {
        await _delay(_backoff(++_failures));                 // 2, 4, 8, … 60초
        _again = true;
      } else { _failures = 0; }
    } while (_again && !_stopped);
  }

  Future<_Outcome> _sendAll() async {
    while (true) {
      final batch = await _store.takePending(limit: 100);    // 세션 먼저, 남는 자리에 세트
      if (batch.isEmpty) return _Outcome.done;
      final SyncResults results;
      try {
        results = await _api.sync(batch.toRequestJson());
      } on SessionExpiredException { _stopped = true; return _Outcome.done; }
      on ApiException catch (e) when e.code == 'INVALID_INPUT' {   // 실제 구현은 if로
        await _store.markFailed(batch, 'BATCH_INVALID'); continue;
      } on AppException { return _Outcome.retry; }           // 연결·500·SYNC_BUSY
      await _store.applyResults(batch, results);             // 보낸 수정 시각과 같을 때만 SYNCED
    }
  }
}
```

### 결과 반영 (`workout_store.dart`)

```dart
// 보내는 동안 사용자가 고쳤으면 client_updated_at이 달라져 0행 → PENDING으로 남아 다음에 새 값이 간다
await txn.update('sets', {'sync_state': 'SYNCED'},
    where: 'client_id = ? AND client_updated_at = ?', whereArgs: [item.clientId, item.sentUpdatedAtMicros]);
```

### 기본값 (`workout_recorder.dart`, FR-28)

```dart
// 같은 세션의 앞 세트 → 없으면 그 종목의 지난 기록(지운 세트·지운 세션 제외) → 없으면 빈 값
Future<SetDefaults> defaultsFor(String sessionClientId, int exerciseId);
```

### 수정 시각 (항상 커지게)

```dart
int nextUpdatedAt(int? previousMicros) {
  final now = _clock().toUtc().microsecondsSinceEpoch;
  return previousMicros != null && now <= previousMicros ? previousMicros + 1 : now;
}
```

## 정합성·동시성·멱등성

- **유실 0:** 모든 기록은 기기에 먼저 쓴다. SYNCED로 바꾸는 것은 서버가 APPLIED·IGNORED를 돌려준 항목뿐이다.
- **보내는 중 수정:** 보낸 수정 시각 비교로, 응답이 늦게 와도 그 사이 고친 값이 "완료"로 묻히지 않는다.
- **겹쳐 보내기:** single-flight. 재전송은 서버가 멱등이라 안전하지만, 앱이 먼저 겹치지 않게 한다.
- **세션보다 세트가 먼저 가는 경우:** 묶음에 세션을 먼저 담는다. 100건 경계로 세션이 다음 묶음으로 밀리면 세트가 SESSION_NOT_FOUND → PENDING으로 남아 다음 묶음에서 성공한다.
- **회원 바뀜:** DB 주인과 현재 회원이 다르면 기기 기록을 지우고 주인을 바꾼 뒤에만 보낸다.

## 실패·대체 경로

| 실패 | 동작 |
| --- | --- |
| 연결 끊김·타임아웃·500·`SYNC_BUSY` | PENDING 유지, 2→4→8→16→32→60초 간격으로 다시 시도. 성공하면 간격 초기화 |
| 세션 만료 | 전송 멈춤 (인터셉터가 로그인 화면으로 보냄) |
| 항목 FAILED (값 오류·모르는 종목) | FAILED로 표시, 다시 보내지 않음. 기기 기록은 남김 |
| 항목 FAILED (SESSION_NOT_FOUND) | PENDING 유지 |
| 묶음 400 `INVALID_INPUT` | 그 묶음 항목을 FAILED로 (영원한 재전송 방지) |
| 종목 사전 받기 실패 | 기기 저장본 사용 (없으면 빈 목록, 013이 안내) |

## 테스트 목록

규칙은 008·010과 같다(Given-When-Then, 한글 이름, mocktail, `TZ=Asia/Seoul`). DB는 `sqflite_common_ffi` 메모리 DB, 서버는 `FakeHttpAdapter`, 시각은 `clockProvider`, 기다리기는 즉시 끝나며 기다린 시간을 기록하는 가짜.

기록 (`workout_recorder_test.dart`)
- [ ] 1. `운동을 시작하면 전송 대기 세션이 기기에 저장된다`
- [ ] 2. `세트 기본값은 같은 세션의 앞 세트 값이다`
- [ ] 3. `세션에 앞 세트가 없으면 그 종목의 지난 기록을 기본값으로 쓴다` (지운 세트·지운 세션 제외)
- [ ] 4. `세트를 지우면 행은 남고 삭제 표시와 함께 전송 대기가 된다`
- [ ] 5. `같은 순간에 다시 고쳐도 수정 시각은 이전보다 커진다`
- [ ] 6. `완료 요약은 완료되고 지우지 않은 세트만으로 세트 수와 볼륨을 계산한다`
- [ ] 7. `DB를 다시 열어도 전송 대기 기록이 남아 있다` (파일 DB를 닫았다 다시 열기 = 앱 재시작)

전송 (`sync_engine_test.dart`)
- [ ] 8. `전송 대기 세션과 세트를 보내고 APPLIED와 IGNORED는 전송 완료가 된다`
- [ ] 9. `100건이 넘으면 나눠서 보내고 묶음마다 세션을 세트보다 먼저 담는다`
- [ ] 10. `보내는 동안 고친 세트는 응답이 와도 전송 대기로 남는다`
- [ ] 11. `값 오류로 실패한 항목은 실패로 표시하고 다시 보내지 않는다`
- [ ] 12. `세션을 못 찾아 실패한 세트는 전송 대기로 남아 다음에 다시 보낸다`
- [ ] 13. `연결이 끊기면 전송 대기를 유지하고 2초 4초로 간격을 늘려 다시 시도한다`
- [ ] 14. `서버가 SYNC_BUSY면 다시 시도한다`
- [ ] 15. `보내는 중에 또 예약해도 동시에 두 번 보내지 않고 끝난 뒤 한 번 더 보낸다`
- [ ] 16. `세션이 만료되면 다시 시도하지 않는다`
- [ ] 17. `묶음 형식 오류(400)면 그 묶음 항목을 실패로 표시해 계속 다시 보내지 않는다`
- [ ] 18. `다른 회원으로 로그인하면 이전 회원의 기기 기록을 지우고 보내지 않는다`

종목 사전·전송 대기 수 (`exercise_catalog_test.dart`, `workout_store_test.dart`)
- [ ] 19. `종목 사전을 받아 기기에 저장한다`
- [ ] 20. `종목 사전을 받지 못하면 기기에 저장된 사전을 쓴다`
- [ ] 21. `전송 대기 수는 기록하면 늘고 전송이 끝나면 준다`
- [ ] 22. `시각은 UTC 마이크로초로 저장되고 보낼 때 같은 값이 나간다` (UTC와 한국 날짜가 갈리는 값)

앱 생명주기 (`app_lifecycle_test.dart`, 위젯)
- [ ] 23. `앱이 다시 앞으로 오면 전송을 시도한다`

수동 확인 (013 화면이 없으므로 이번에는 테스트로만. 시뮬레이터 확인은 013에서 기록부터 전송까지 함께)

## 작업 순서

1. `feat/workout-sync-server`에서 `feat/workout-logging-app` 브랜치 → 계획 문서 첫 커밋
2. 패키지 추가 (`flutter pub add`, 위 버전)
3. 시그니처(모델, DB, 저장소, API, 기록, 전송 엔진, 종목 사전, 대기 provider) → 테스트 1~23 → 실패 확인 → 보고
4. 구현: DB·저장소 → API → 기록 → 전송 엔진 → 종목 사전 → 앱 생명주기
5. `/review-change` → 반영 → 커밋. ai-log는 운동 기록(011~013)이 끝난 뒤 한 줄. push·PR은 사용자

## 확인 필요

- 위 "결정" 표의 패키지 3가지 (계획 승인으로 확정. 바꾸려면 승인 전에 알려 주세요)

## 변경 이력
- 2026-11-29: 승인. 앱 운동 기록을 012(저장·전송, 화면 없음)와 013(화면)으로 나눔. 승인 전 "한눈에 보기" 추가. 011이 main에 머지돼 main에서 분기
- 2026-11-29: 구현 중 바뀐 점
  - 묶음 400의 실패 이유는 고정값(`BATCH_INVALID`) 대신 서버 `code`를 그대로 적는다.
  - 기기 세션이 이미 실패(FAILED)인데 그 세트가 SESSION_NOT_FOUND를 받으면 세트도 실패로 둔다 (세션이 영원히 안 가므로 대기로 두면 예약마다 다시 보냄).
  - 한 번의 전송(`_sendAll`) 안에서는 이미 보낸 항목을 다시 꺼내지 않는다 (대기로 남은 항목으로 맴돌지 않게).
  - 회원 id는 access 토큰의 sub를 읽는 `currentUserIdProvider`(`features/auth/data/current_user.dart`)로 둔다.
- 2026-11-29: 리뷰 지적 6건 반영 (테스트 23 → 29개)
  1. 무게·RPE 형식: 기록기가 저장 전에 서버와 같은 범위로 검사(ArgumentError). 기기에 숫자로 못 바꾸는 값이 있으면 전송 엔진이 그 세트만 `INVALID_VALUE` 실패로 두고 나머지는 보낸다 (전에는 본문을 만들다 예외가 나 전송이 영구히 멈췄다).
  2. 다시 시도는 연결 실패·5xx(`SYNC_BUSY` 포함)만. 403·404 등 다른 4xx는 멈춘다 (기록은 대기로 남음).
  3. `updateSet(clearRpe: true)`로 RPE를 비울 수 있다.
  4. 전송 대기 수: 변경 알림을 먼저 구독한 뒤 처음 개수를 센다.
  5. 기록기의 쓰기를 차례로 한다 (같은 세트를 동시에 고쳐도 두 변경이 모두 남음).
  6. 실패한 세션의 세트 분기, 형식 오류, 403에 테스트 추가.
