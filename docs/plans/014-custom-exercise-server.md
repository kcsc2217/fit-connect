# 014 사용자 종목 추가 (서버) 구현 계획

- 명세: docs/specs/custom-exercise.md (확정 2026-11-29)
- 크기: L의 일부 (사용자 종목 추가 FR-26 중 1/2, 서버 M). 다음은 015 앱
- 상태: 승인됨 (2026-11-29)
- 브랜치: `feat/custom-exercise-server` (`docs/fr26-custom-exercise`에서 분기. 그 PR이 먼저 머지되면 main 기준으로 맞춘다)

## Context

공용 종목 사전(65개)에 없는 헬스장 기구 종목을 회원이 직접 만들어 기록할 수 있게 한다 (PRD v2.2에서 1차로 올림). 이번 계획은 서버 쪽: 내 종목 만들기·지우기 API, 조회·동기화·후보 조회에 "공용 + 내 종목" 조건. 명세의 결정 9개(상한 100, 분당 10회, 지우기만, 휴식 복합 120/단일 90 등)를 그대로 따른다.

**지금 코드의 주의점:** 종목 조회(`findAllByActiveTrue…`), 동기화 검사(`activeIds()`), 후보 조회(`findActiveOwning/Bodyweight`)가 모두 "활성 종목 전부"를 본다. 사용자 종목이 생기면 **남의 종목이 그대로 보이고 기록된다.** 세 곳 모두 회원 id 조건을 넣는 것이 이번 작업의 핵심이다.

## 접근

- 같은 `exercise` 테이블에 `owner_user_id` 등 컬럼 4개를 더한다 (명세 "데이터"). 공용 종목은 모두 NULL이라 기존 값·제약에 영향이 없다.
- 만들기는 동기화와 같은 방식: **회원별 Redis 락**(트랜잭션 밖에서 잡고 커밋 뒤 해제)으로 같은 회원의 만들기를 줄 세운다. 그래야 "활성 100개 상한"과 "같은 이름 금지" 검사가 동시 요청에도 맞다. DB 유니크 `(owner_user_id, client_id)`, `(owner_user_id, name_key)`가 최후 안전망이다.
- 속도 제한은 Redisson `RRateLimiter`(회원당 분당 10회). 서버 메모리에 상태를 두지 않는다.
- 재시도(같은 `clientId`)는 속도 제한보다 먼저 확인해, 연결이 불안정해 다시 보낸 요청이 제한에 걸리지 않게 한다.
- 지우기는 비활성화 + `name_key`를 NULL로 비운다 (MySQL 유니크는 NULL끼리 겹쳐도 된다 → 같은 이름으로 다시 만들 수 있다).

## 변경 파일

| 파일 | 변경 | 내용 |
| --- | --- | --- |
| db/migration/V7__custom_exercise.sql | 신규 | 컬럼 4개, 유니크 2개, 인덱스, FK |
| workout/domain/Exercise.kt | 수정 | `ownerUserId`, `clientId`, `nameKey`, `similarExerciseId` + `@Table` 제약, `Exercise.custom(...)` 생성 함수, `deactivate()` |
| workout/domain/CustomExerciseName.kt | 신규 | 이름 정규화·검증 (공백 정리, 2~30자, 허용 문자, 도메인 모양 거절), `nameKey` |
| workout/repository/ExerciseRepository.kt | 수정 | 조회·활성 id·후보 쿼리에 `ownerUserId IS NULL OR = :userId`, `findByOwnerUserIdAndClientId`, `findByOwnerUserIdAndNameKey`, `countByOwnerUserIdAndActiveTrue`, `countByOwnerUserId` |
| workout/service/ExerciseService.kt | 수정 | `findAllActive(userId)`, `activeIds(userId)`, `findCandidates(userId, …)` (회원 id 필수) |
| workout/service/CustomExerciseService.kt | 신규 | 만들기(재시도·제한·락·검사·저장), 지우기 |
| workout/controller/ExerciseController.kt | 수정 | `POST`, `DELETE /{id}`, `GET`에 회원 id |
| workout/dto/ExerciseDtos.kt | 수정 | `CreateExerciseRequest`, `ExerciseResponse`에 `custom`, `imageCode` |
| workout/service/WorkoutSyncService.kt | 수정 | `exerciseService.activeIds(userId)` |
| common/exception/ErrorCode.kt | 수정 | `CUSTOM_EXERCISE_DUPLICATE`(409), `CUSTOM_EXERCISE_LIMIT`(409), `TOO_MANY_REQUESTS`(429), `EXERCISE_NOT_FOUND`(404), `EXERCISE_BUSY`(503, 락 대기 초과) |
| common/exception/BusinessException.kt, GlobalExceptionHandler.kt | 수정 | 응답에 추가 속성(`existingExerciseId`)을 싣는 `properties` |
| resources/application.yml | 수정 | `fitness.workout.custom-exercise.max-active: 100`, `rate-per-minute: 10` |
| test: ExerciseSeedTest | 수정 | 공용 종목(`ownerUserId == null`)만 CSV와 비교 (통합 테스트가 만든 사용자 종목은 롤백되지 않는다) |
| test: 아래 테스트 목록 | 신규·수정 | |
| docs/db-schema.md, CLAUDE.md, README.md | 수정 | 컬럼, 진행 상황, API 목록 |

## 데이터 변경

```sql
-- V7__custom_exercise.sql
ALTER TABLE exercise
    ADD COLUMN owner_user_id       BIGINT      NULL COMMENT 'NULL이면 공용, 값이 있으면 그 회원 전용 (FR-26)',
    ADD COLUMN client_id           BINARY(16)  NULL COMMENT '앱이 만든 UUID (만들기 재시도 판별)',
    ADD COLUMN name_key            VARCHAR(50) NULL COMMENT '정규화한 이름 (같은 이름 판별). 지우면 NULL',
    ADD COLUMN similar_exercise_id BIGINT      NULL COMMENT '비슷한 공용 종목 (사진·분류)',
    ADD UNIQUE KEY uk_exercise_owner_client (owner_user_id, client_id),
    ADD UNIQUE KEY uk_exercise_owner_name (owner_user_id, name_key),
    ADD KEY idx_exercise_owner_active (owner_user_id, active),
    ADD CONSTRAINT fk_exercise_similar FOREIGN KEY (similar_exercise_id) REFERENCES exercise (id);
```

- 공용 종목은 네 컬럼 모두 NULL → 유니크에 걸리지 않는다.
- 사용자 종목 값: `code = "U{userId}_{순번}"`(순번 = 그 회원이 만든 종목 수 + 1, 지운 것 포함 → 재사용 없음, 회원 락 안에서 정함), `name_en = name_ko`, `min_level = BEGINNER`, `default_rest_sec = 복합 120 / 단일 90`, `source_id = NULL`, 장비 행 없음.

## API

| 메서드 | 경로 | 요청 | 응답 | 에러 |
| --- | --- | --- | --- | --- |
| POST | /api/v1/exercises | `{clientId, nameKo, bodyPart, loadType, compound, similarExerciseId?}` | 201 `ExerciseResponse` (재시도도 201 + 처음 것) | 400 INVALID_INPUT, 409 CUSTOM_EXERCISE_DUPLICATE(+existingExerciseId), 409 CUSTOM_EXERCISE_LIMIT, 429 TOO_MANY_REQUESTS, 503 EXERCISE_BUSY |
| DELETE | /api/v1/exercises/{id} | - | 204 (이미 지운 내 종목도 204) | 404 EXERCISE_NOT_FOUND (공용·남의 것·없음) |
| GET | /api/v1/exercises | - | `ExerciseResponse[]`: 공용 + 내 활성 종목, 부위·id 순 | - |

`ExerciseResponse`에 `custom: Boolean`, `imageCode: String?` 추가 (공용: 자기 code, 내 종목: 비슷한 종목 code 또는 null). 기존 필드는 그대로라 012 앱은 깨지지 않는다.

## 핵심 코드 스케치

```kotlin
// CustomExerciseService.create
fun create(userId: Long, req: CreateExerciseRequest): ExerciseResponse {
    val name = CustomExerciseName.parse(req.nameKo)            // 실패: InvalidInputException("nameKo", …)
    // 1) 재시도는 제한·락 전에: 이미 만든 것이면 그대로 (값이 달라도 처음 것)
    repo.findByOwnerUserIdAndClientId(userId, req.clientId)?.let { return response(it) }
    // 2) 속도 제한 (회원당 분당 N회)
    val limiter = redisson.getRateLimiter("rate:custom-exercise:$userId").apply {
        trySetRate(RateType.OVERALL, ratePerMinute, 1, RateIntervalUnit.MINUTES)
        expire(Duration.ofMinutes(2))
    }
    if (!limiter.tryAcquire()) throw BusinessException(ErrorCode.TOO_MANY_REQUESTS)
    // 3) 회원 락 → 트랜잭션 → 커밋 → 해제 (WorkoutSyncService.sync와 같은 모양)
    return withUserLock("custom-exercise:$userId") {
        tx.execute { createLocked(userId, req, name) }!!
    }
}

private fun createLocked(userId: Long, req: CreateExerciseRequest, name: CustomExerciseName): ExerciseResponse {
    userService.requireRecordable(userId)
    repo.findByOwnerUserIdAndClientId(userId, req.clientId)?.let { return response(it) }      // 락 대기 중 들어온 재시도
    repo.findByOwnerUserIdAndNameKey(userId, name.key)?.let {
        throw CustomExerciseDuplicateException(it.id!!)          // 409 + existingExerciseId
    }
    if (repo.countByOwnerUserIdAndActiveTrue(userId) >= maxActive) throw BusinessException(ErrorCode.CUSTOM_EXERCISE_LIMIT)
    val similar = req.similarExerciseId?.let { id ->
        repo.findByIdOrNull(id)?.takeIf { it.ownerUserId == null && it.active }
            ?: throw InvalidInputException("similarExerciseId", "고를 수 없는 종목입니다")
    }
    val seq = repo.countByOwnerUserId(userId) + 1
    return response(repo.saveAndFlush(Exercise.custom(userId, req.clientId, "U${userId}_$seq", name, req.bodyPart, req.loadType, req.compound, similar?.id)))
    // 유니크 위반(락이 풀린 뒤의 경쟁 등)은 DataIntegrityViolationException → 다시 조회해 재시도면 처음 것(201), 이름이면 409로 바꾼다
}

// 지우기: 내 종목만. 없으면·남의 것·공용이면 404. 이미 지웠으면 그대로 204
@Transactional
fun delete(userId: Long, id: Long) {
    val e = repo.findByIdOrNull(id)?.takeIf { it.ownerUserId == userId } ?: throw BusinessException(ErrorCode.EXERCISE_NOT_FOUND)
    e.deactivate()   // active = false, nameKey = null
}
```

```kotlin
// ExerciseRepository: 남의 종목을 빼는 조건을 세 쿼리 모두에
@Query("SELECT e FROM Exercise e WHERE e.active = true AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId) ORDER BY e.bodyPart, e.id")
fun findVisibleActive(userId: Long): List<Exercise>

@Query("SELECT e.id FROM Exercise e WHERE e.active = true AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId)")
fun findVisibleActiveIds(userId: Long): List<Long>
// findActiveOwning / findActiveBodyweight 에도 같은 조건 + userId 인자. 사용자 종목은 장비 행이 없어 맨몸처럼 항상 후보
```

```kotlin
// CustomExerciseName: 앞뒤 공백 제거, 연속 공백 하나로 → 2~30자, [가-힣A-Za-z0-9 ()\-./]만,
// "www." 또는 "글자.영문2자 이상"(예: abc.com) 모양이면 거절. key = 공백 제거 + 영문 소문자
```

응답 `imageCode`는 목록의 `similarExerciseId`를 모아 한 번에 읽는다 (종목마다 조회하지 않음, N+1 방지).

## 정합성·동시성·멱등성

| 깨질 수 있는 곳 | 막는 방법 |
| --- | --- |
| 버튼 두 번·재시도로 같은 종목 둘 | `clientId` 재확인(락 밖·안) + 유니크 `(owner_user_id, client_id)` |
| 같은 이름을 동시에 두 개 | 회원 락으로 줄 세움 + 유니크 `(owner_user_id, name_key)` |
| 99개일 때 동시에 여러 개 → 101개 | 회원 락 안에서 세고 저장 (유니크로는 못 막으므로 락이 필수) |
| 순번 `code` 충돌 | 회원 락 안에서 정하고, 지운 것도 세서 재사용 없음. 전역 유니크 `uk_exercise_code`가 안전망 |
| 남의 종목이 보이거나 기록됨 | 조회·활성 id·후보 쿼리 모두 회원 조건. 남의 종목 지우기는 404 |
| 지운 종목의 지난 기록 | 행을 지우지 않고 비활성화 → FK·개인 기록 유지. 기존 세트 수정은 지금처럼 허용 |

락 키: `custom-exercise:{userId}` (동기화 락 `workout-sync:{userId}`와 별개 — 서로 막을 이유가 없다).

## 실패·대체 경로

- Redis 장애: 락·속도 제한을 못 하면 만들기는 실패(500)한다. 기록·조회는 Redis를 쓰지 않으므로 영향 없음. 동기화와 같은 정책.
- 락 대기 5초 초과: 503 `EXERCISE_BUSY`, 앱은 다시 시도.
- 외부 호출(LLM 등) 없음.

## 테스트 목록

이름 규칙 (단위, `CustomExerciseNameTest`)
- [ ] 1. `앞뒤 공백을 지우고 연속 공백을 하나로 만든다`
- [ ] 2. `한 글자 이름은 거절한다`
- [ ] 3. `30자를 넘는 이름은 거절한다`
- [ ] 4. `한글 자음만 있는 이름은 거절한다`
- [ ] 5. `허용하지 않은 기호가 있으면 거절한다`
- [ ] 6. `도메인 모양의 이름은 거절한다`
- [ ] 7. `같은 이름 판별 키는 공백을 빼고 영문을 소문자로 바꾼다`

만들기 (통합, `CustomExerciseControllerTest`)
- [ ] 8. `내 종목을 만들면 201과 서버가 채운 값으로 돌려준다` (code U…, 휴식 120/90, custom=true)
- [ ] 9. `같은 clientId로 다시 보내면 처음 만든 종목을 그대로 돌려준다` (값이 달라도, 행 1개)
- [ ] 10. `같은 이름의 내 종목이 있으면 409와 기존 종목 id를 돌려준다` (공백·대소문자만 다른 이름 포함)
- [ ] 11. `공용 종목과 같은 이름은 만들 수 있다`
- [ ] 12. `활성 종목이 100개면 409로 거절한다`
- [ ] 13. `분당 만들기 횟수를 넘으면 429로 거절한다`
- [ ] 14. `비슷한 종목으로 내 종목이나 없는 종목을 고르면 400으로 거절한다`
- [ ] 15. `비슷한 종목을 고르면 그 종목의 code를 사진 code로 준다`
- [ ] 16. `이름 규칙을 어기면 400 INVALID_INPUT과 nameKo 오류를 준다`

동시성 (통합, `CustomExerciseConcurrencyTest`)
- [ ] 17. `같은 이름을 동시에 10번 만들면 하나만 생긴다`
- [ ] 18. `같은 clientId를 동시에 10번 보내면 하나만 생기고 모두 같은 종목을 받는다`
- [ ] 19. `99개일 때 다른 이름을 동시에 5번 만들면 100개에서 멈춘다`

지우기 (통합)
- [ ] 20. `내 종목을 지우면 204이고 목록에서 빠진다`
- [ ] 21. `남의 종목이나 공용 종목을 지우면 404다`
- [ ] 22. `이미 지운 내 종목을 다시 지우면 204다`
- [ ] 23. `지운 종목과 같은 이름으로 다시 만들 수 있다`

조회·동기화·후보 (통합 / 저장소)
- [ ] 24. `종목 사전에 공용 종목과 내 종목만 보이고 남의 종목은 보이지 않는다` (ExerciseControllerTest)
- [ ] 25. `내 종목으로 새 세트를 동기화하면 저장된다` (WorkoutSyncControllerTest)
- [ ] 26. `남의 종목으로 새 세트를 동기화하면 UNKNOWN_EXERCISE로 실패한다`
- [ ] 27. `지운 종목으로 새 세트를 동기화하면 UNKNOWN_EXERCISE로 실패한다`
- [ ] 28. `후보 종목에 내 종목은 들어가고 남의 종목은 빠진다` (ExerciseServiceTest, 기존 후보 테스트는 회원 id 인자만 추가)
- [ ] 29. `지우면 같은 이름 판별 키가 비어 유니크 제약에 걸리지 않는다` (저장소)
- [ ] 기존: `ExerciseSeedTest`는 공용 종목만 비교하도록 바꾸고 계속 통과, `SchemaValidationTest` 통과

## 작업 순서

1. 계획 문서 커밋 (`docs/plans/014-custom-exercise-server.md`)
2. 시그니처(마이그레이션, 엔티티 필드, DTO, 서비스·컨트롤러 뼈대, 에러 코드) → 테스트 1~29 → 실패 확인 → 보고
3. 구현: 이름 규칙 → 저장소 쿼리(회원 조건) → 조회·동기화·후보 → 만들기(재시도·제한·락) → 지우기
4. `./gradlew test` 전체 통과 → `/review-change` → 반영 → 커밋. push·PR은 사용자

## 확인 필요

- 응답에 추가 속성을 싣기 위해 공통 `BusinessException`에 `properties`(기본 빈 값)를 더한다. 다른 기능에는 영향 없음
- 락 대기 초과용 `EXERCISE_BUSY`(503)는 명세에 없던 코드다 (동기화의 `SYNC_BUSY`와 같은 역할)

## 변경 이력
- 2026-11-29: 계획 그대로 승인
- 2026-11-29 (구현 후, 사용자 결정): **회원별 Redis 락을 뺐다.** 사용자가 "드문 상황을 가정해 락까지 가는 건 과하다"고 판단.
  - 같은 이름·재시도는 DB 유니크 두 개가 막고, 위반하면 이긴 쪽 기준 응답(처음 것 또는 409)으로 바꾼다. 트랜잭션 안에서도 재시도(`clientId`) 확인을 같은 이름 확인보다 먼저 한다 (방금 먼저 저장된 같은 요청이 409가 되지 않게).
  - 활성 100개 상한은 "대략적인 상한"이 됐다: 같은 회원이 동시에 보내면 조금 넘을 수 있고, 속도 제한(분당 10회)이 넘는 양을 묶는다.
  - `code`는 순번(`U{userId}_{n}`) 대신 `U` + 무작위 UUID 32자리 (락 없이 순번을 매기면 동시 요청이 같은 순번을 받는다).
  - `EXERCISE_BUSY`(503)와 동시성 테스트 19번을 지웠다. 서버 테스트 216개.
  - 지운 종목 행 쌓임 (사용자 결정: 지금대로): 지우기는 항상 비활성화라 만들기·지우기를 반복하면 행이 남는다. 속도 제한은 늘어나는 속도만 늦춘다 (회원당 하루 최대 14,400행). 1차는 지인 규모라 그대로 두고, 모니터링에서 보이면 "그 종목을 쓴 세트가 없으면 실제 삭제"를 더한다.
- 2026-11-29 (사용자 결정): **속도 제한을 Redis `RRateLimiter`에서 DB 개수 세기로 바꿨다.** 대안 5개(Redis, DB, 서버 메모리, 앞단 nginx·게이트웨이, 제한 없음)를 비교해 사용자가 골랐다.
  - 막으려는 것이 "행이 쌓이는 것"이라 행을 세는 방식이 목적과 맞고, 이 기능이 Redis 없이 동작한다. 테스트가 Redis 키를 지울 필요도 없어졌다 (Redis 방식에서는 테스트 DB의 회원 id가 실행마다 다시 쓰여 이전 실행의 횟수를 물려받았다).
  - "최근 1분 동안 만든 행 수"(`countByOwnerUserIdAndCreatedAtAfter`, 지운 종목 포함)를 행을 만들기 직전에 센다. 재시도·같은 이름·상한·입력 오류는 행을 만들지 않으므로 세지 않는다. 동시 요청이면 조금 넘을 수 있다 (대략적인 선).
- 2026-11-29 리뷰 (`/review-change`): 지적 10건(중간 1, 낮음 9). 사용자 결정으로 **중간 1건만 반영.**
  - 반영 1: "같은 이름 동시 10번" 테스트가 행 수만 봐서, 진 요청이 500(다시 던진 유니크 위반)이어도 통과했다. 성공 1 + 409 9개(+ 이긴 종목 id)까지 확인하도록 고쳤다 (`resolveConflict`를 일부러 망가뜨려 테스트가 실패하는 것 확인).
  - 미반영 (낮음, 필요해지면 다시 본다):
    - 이름 링크 검사의 오탐·누락 (`DB.Press` 거절, `네이버.com` 통과), 줄바꿈을 공백으로 바꿔 받음(명세는 "불가"), 기호만으로 된 이름(`..`) 허용
    - 지운 종목과 같은 `clientId`로 다시 보내면 지운 종목을 201로 돌려줌 (앱은 추가마다 새 `clientId`라 드묾)
    - 경쟁 중 데드락·잠금 대기 초과는 500 (재현되지 않음)
    - 테스트 두 개가 시나리오 두 개씩 담음, 429 테스트의 10번째 성공·장비 없는 후보 경로의 owner 조건·`fk_exercise_similar` 저장소 테스트 없음
    - `ExerciseRepository.findByCode`에 회원 조건 없음 (지금은 테스트만 씀. **오늘의 운동에서 code로 종목을 찾을 때 공용·내 종목 조건을 꼭 넣는다**)
    - `docs/db-schema.md` 새 컬럼 4줄이 빈 줄로 표와 떨어짐
