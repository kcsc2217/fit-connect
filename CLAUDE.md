# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# Traffic-Gym (나만의 트레이너 쌤)

내 신체 정보와 운동 기록을 아는 AI 트레이너가 매일 오늘의 운동·식단을 짜서 알려주는 앱의 백엔드. 요구사항은 `docs/prd.md`(v2), DB는 `docs/db-schema.md`가 기준이다.

> **진행 상황:** 엔티티 재구성(`docs/plans/001`~`004`)으로 모든 모듈(user, workout, routine, notification, llm, challenge, analytics)의 엔티티와 마이그레이션(V1~V5)을 만들었다. 공통 에러 응답(005)과 인증 1-A(006: JWT 발급·갱신·로그아웃, 내 정보 조회)와 1-B(007: 카카오·구글 id_token 검증)까지 구현했다. 008로 `app/`에 Flutter 앱 뼈대(로그인 → 내 정보, 아래 "앱")를 만들었고, 카카오·구글 실제 로그인을 시뮬레이터에서 확인했다. 온보딩(`docs/specs/onboarding.md`)은 서버 009(프로필 제출·조회 API)와 앱 010(3단계 입력 화면)으로 구현했다. 운동 기록(`docs/specs/workout-logging.md`)은 서버 011(묶음 동기화·종목 조회 API)과 앱 012(화면 없이 기기 저장소·자동 전송·종목 사전), 앱 013(종목 고르기·세트 기록·휴식 타이머·완료 화면)까지 구현했다. 사용자 종목 추가(`docs/specs/custom-exercise.md`, FR-26)는 서버 014(만들기·지우기 API, 조회·동기화·후보에 "공용 + 내 종목")까지 구현했다. 다음은 앱 015(종목 추가 화면)다.

## 아키텍처 원칙
- 숫자(무게·세트·반복 수·칼로리)는 서버 규칙이 계산한다. LLM은 종목 구성·순서·문구만 만든다.
- LLM에는 서버가 SQL로 거른 후보 종목만 넘긴다. LLM 응답은 JSON 스키마·규칙 검증을 통과해야 저장하고, 실패하면 대체 응답(기본 루틴)을 쓴다.
- 멱등성이 필요한 쓰기는 `(user_id, client_id)` 유니크 제약 + upsert로 처리한다. 운동 기록 동기화(011)는 JDBC로 "INSERT 시도 → 중복 키면 조건부 UPDATE(`deleted = 0 AND client_updated_at < 새 값`)"를 하고, 같은 회원의 동기화는 Redis 락(`workout-sync:{userId}`, 트랜잭션 밖에서 잡고 커밋 뒤 해제)으로 줄 세운다. 락 없이 같은 키가 동시에 오면 MySQL 데드락이 난다 (중복 키 INSERT의 S 잠금 → UPDATE의 X 잠금).
- 동시성이 필요한 쓰기(챌린지 정원 등)는 `docs/decisions/`의 결정을 따른다. Redis 원자 연산 + DB 유니크 제약을 최후 안전망으로 둔다.
- 서버 메모리에 상태를 두지 않는다 (여러 대로 늘려도 동작해야 한다).
- 성공 응답은 DTO를 감싸지 않고 그대로 반환한다. 에러는 ProblemDetail + `code`로 응답한다 (`docs/decisions/0003-error-response-format.md`). 우리 코드는 `BusinessException(ErrorCode)`를 던지고, 새 에러 코드는 기능을 만들 때 `ErrorCode`에 추가한다. 서비스에서 하는 입력 검증(현재 시각·시간대가 필요한 값)은 `InvalidInputException(field, reason)`을 던지면 `@Valid` 실패와 같은 `INVALID_INPUT` + `errors[]`로 응답한다.

## 작업 절차
모든 작업은 `docs/workflow.md`의 절차(명세 → 계획 → 테스트 먼저 → 구현 → 리뷰 → 성능 확인 → 기록)를 따른다. 각 단계에는 `.claude/skills/`의 스킬이 있다.

- **작업을 시작할 때 크기(S/M/L)를 제안하고 사용자 확정을 받는다.** 기준은 위험도다. 동시성·멱등성·LLM이 걸리면 최소 M.
- S: 채팅으로 계획(고칠 파일, 내용, 테스트)을 말하고 승인받은 뒤 테스트 → 구현.
- M/L: `/plan-feature`로 계획 모드에서 계획(핵심 코드 스케치 포함)을 쓰고, 승인되면 `docs/plans/`에 저장한 뒤 테스트부터 작성한다. L은 계획을 M 단위로 쪼갠다.

## 하지 말 것
- **계획(`docs/plans/`)이 사용자 승인을 받기 전에 구현을 시작하지 않는다.**
- 엔티티를 API 응답으로 직접 반환하지 않는다. 반드시 DTO로 변환한다.
- 테스트 없이 작업을 완료 처리하지 않는다. 모든 API는 통합 테스트를 가진다.
- LLM 응답을 검증 없이 저장하거나 사용자에게 보여주지 않는다.
- 비밀값(API 키, DB 비밀번호)을 코드나 커밋되는 파일에 넣지 않는다.
- `main`에 직접 커밋하지 않는다. 작업마다 브랜치를 만들고 PR + CI 통과 후 머지한다 (`docs/workflow.md` "브랜치와 머지").

## 기술 스택
- Kotlin 1.9.25 / JDK 21 / Spring Boot 3.3.3 / Gradle Kotlin DSL
- MySQL 8.x (JPA + QueryDSL, Flyway), Redis (Spring Data Redis + Redisson)
- Actuator + Micrometer(Prometheus), springdoc-openapi(Swagger)
- 테스트: JUnit5, Mockk, AssertJ
- 카프카는 1차 비목표라 쓰지 않는다 (측정으로 필요가 확인될 때 도입).

## 개발 명령어

```bash
./gradlew build                 # 전체 빌드 (컴파일 + 테스트)
./gradlew bootRun               # 로컬 실행 (local 프로파일, 8080 포트)
./gradlew test                  # 전체 테스트 (로컬 MySQL 필요, 아래 "DB 스키마와 엔티티" 참고)
./gradlew test --tests "com.fitness.user.repository.UserRepositoryConstraintTest"              # 클래스 단위
./gradlew test --tests "com.fitness.user.repository.UserRepositoryConstraintTest.같은 FCM*"     # 메서드 단위 (백틱 테스트명은 글롭 패턴으로 매칭)
```

- Gradle 래퍼는 **8.10 고정**이다. Kotlin 1.9.25의 kapt가 Gradle 9의 API 변경과 호환되지 않아 임의로 올리면 빌드가 깨진다.
- QueryDSL Q클래스는 kapt가 `build/generated/source/kapt/main`에 생성한다. 엔티티 필드를 바꾼 뒤 Q클래스가 안 잡히면 `./gradlew clean compileKotlin`으로 재생성한다.
- formatter는 프로젝트에 없고, ktlint가 로컬에 설치돼 있으면 훅이 수정한 파일에만 적용한다.

### 자동 검증 훅 (`.claude/settings.json`)
- Kotlin 파일 수정 직후: ktlint 포맷(설치 시) + `compileKotlin compileTestKotlin`. 실패하면 에러가 돌아오니 바로 고친다.
- Dart 파일(`app/`) 수정 직후: `dart format` + `flutter analyze` (info도 실패로 본다, CI와 같음).
- 작업 종료 시: 서버 코드 변경이 있으면 `./gradlew test`, `app/` 변경이 있으면 `flutter test`. 실패하면 최대 3번까지 스스로 고친다.
- 훅이 잡은 오류는 `.claude/hooks/caught.log`에 쌓인다 (`docs/ai-log.md` 기록용).
- 턴 시작·끝 시각은 `.claude/hooks/timing.log`에 쌓인다 (UserPromptSubmit·Stop 훅). ai-log의 "Claude 작업 시간" 계산용.

### CI (`.github/workflows/ci.yml`)
- GitHub Actions. `main`에 push할 때와 PR마다 `./gradlew test`를 돌린다. 같은 브랜치에 새 커밋이 오면 이전 실행은 취소된다.
- MySQL 8.4·Redis 7은 서비스 컨테이너로 띄운다. DB 계정은 `application-local.yml`이 없어 환경변수(`SPRING_DATASOURCE_USERNAME`·`PASSWORD`)로 넣는다. 일회용 컨테이너 값이라 비밀값이 아니다. DB 주소는 `application-test.yml`의 `fitness_test` 그대로다.
- **테스트에 필요한 설정을 `application-local.yml`에만 넣으면 CI에서 깨진다.** 테스트가 쓰는 값은 `application-test.yml`에 둔다 (local 설정은 CI에 없다).
- 실패하면 Actions 실행 화면의 `test-report` 아티팩트(HTML)에서 깨진 테스트를 본다. 로그와 아티팩트는 GitHub 로그인이 있어야 보인다.
- `main` 보호 규칙의 필수 체크가 이 워크플로의 `test` 작업이다. 작업 이름을 바꾸면 보호 규칙의 체크도 함께 바꿔야 한다 (안 그러면 머지가 영원히 막힌다).

## 패키지 구조

모듈러 모놀리스. **모듈(도메인)별 패키지, 모듈 내부는 레이어별**로 구성한다. (`com.fitness.<module>.<layer>`) 모듈 목록은 PRD 10장, 테이블 소유는 `docs/db-schema.md` 1장을 따른다.

```
com.fitness
├── FitnessApplication.kt
├── config/              # 전역 설정 빈 (JPA Auditing, Swagger, Redis 등)
├── common/              # 모듈에 속하지 않는 공통 코드
│   ├── entity/          # BaseTimeEntity
│   ├── type/            # 여러 모듈이 같이 쓰는 값 (Equipment 등)
│   └── exception/       # GlobalExceptionHandler, BusinessException, ErrorCode (에러 응답 형식은 ADR 0003)
├── user/                # 소셜 로그인, JWT, 온보딩 프로필, 장비, 기기 토큰   ← 인증 1-A·1-B, 온보딩 프로필(009) 구현됨
├── workout/             # 종목 사전, 세션·세트 기록, 오프라인 동기화, PR·주간 볼륨   ← 후보 종목 조회, 묶음 동기화·종목 조회 API(011), 사용자 종목 만들기·지우기(014) 구현됨
├── routine/             # 오늘의 운동 생성 (서버 규칙 + LLM), 기본 루틴 대체   ← 엔티티 구현됨
├── notification/        # 알림 예약, FCM 푸시, 발송 기록   ← 엔티티 구현됨
├── llm/                 # LLM 클라이언트, 프롬프트 버전, 호출 로그, 재시도·대체   ← 엔티티 구현됨
├── challenge/           # 챌린지 선착순 신청 (동시성 실험)   ← 엔티티 구현됨
└── analytics/           # 제품 지표 이벤트 기록 (event_log)   ← 엔티티 구현됨
```

각 모듈 안: `controller/`, `service/`, `domain/`(엔티티·enum), `repository/`, `dto/`. 외부 API 클라이언트는 `client/`.

### 모듈 간 참조 규칙
- 다른 모듈의 **Repository를 직접 주입받지 않는다.** 그 모듈의 Service(공개 인터페이스)를 통해서만 접근한다.
- 엔티티는 **연관관계(`@ManyToOne` 등) 대신 ID 필드**(`userId: Long`)로 참조한다. 모듈 안에서도 마찬가지다.
- 외래 키 제약은 **같은 모듈 안에서만** 마이그레이션 DDL에 건다. 모듈 간에는 ID + 인덱스만 둔다.
- `common`, `config`는 모듈 코드에 의존하지 않는다 (역방향 의존 금지).

## DB 스키마와 엔티티
- 스키마 관리 방식은 `docs/decisions/0001-schema-management.md`. 운영은 Flyway(`src/main/resources/db/migration/V*.sql`) + `ddl-auto=validate`, 로컬은 `ddl-auto=create`.
- **테이블을 바꿀 때는 마이그레이션과 엔티티를 함께 고친다.** 운영에 적용된 마이그레이션 파일은 고치지 않고 새 버전을 추가한다.
- 엔티티에도 유니크 제약·인덱스를 `@Table`에 적는다 (로컬 `create`가 같은 제약을 만들도록).
- 모든 엔티티는 `common.entity.BaseTimeEntity`(`createdAt`, `updatedAt`)를 상속한다.
- 시각은 `Instant`(UTC, `DATETIME(6)`), 사용자 기준 날짜는 `LocalDate`, 사용자 기준 시각은 `LocalTime` (`docs/decisions/0002-utc-instant.md`).
  - UTC 고정은 DB 연결 시간대(`connectionTimeZone=UTC`)로 한다. `hibernate.jdbc.time_zone`은 `LocalTime`까지 밀어서 저장하므로 쓰지 않고, JDBC URL에 `serverTimezone`도 넣지 않는다.
  - 시간 값 컬럼을 추가하면 DB 원본 값을 직접 읽는 테스트를 함께 쓴다 (JPA로 다시 읽으면 변환이 되돌려져 버그가 안 보인다).
  - 현재 시각은 `Instant.now()`가 아니라 `Clock` 빈(`config/ClockConfig`)에서 읽는다. 이 시계는 `DATETIME(6)`과 같은 마이크로초 단위로 끊는다. 리눅스(CI·운영) 시계는 나노초라 그대로 저장하면 MySQL이 반올림해 메모리 값과 DB 값이 달라진다 (맥은 원래 마이크로초라 로컬에서는 안 보인다).
- 상태값은 `@Enumerated(EnumType.STRING)` + `VARCHAR`. 무게·키·체중은 `BigDecimal` + `precision/scale`.
- DDL 타입이 Kotlin 타입과 다르게 매핑되면(`TINYINT` 등) `@JdbcTypeCode`로 맞춘다. 맞는지는 `SchemaValidationTest`가 확인한다.
- 복합 키는 `@IdClass`가 아니라 `@Embeddable` + `@EmbeddedId` (kotlin-jpa 플러그인이 기본 생성자를 만들어 주도록).
  - ID를 직접 정하는 엔티티를 새 객체로 `save()`하면 merge되고, 반환된 객체의 `createdAt`은 null이다. 응답에 쓸 때는 다시 조회한다.
- 로컬 `create`에서는 FK가 생기지 않는다 (엔티티에 연관관계가 없어서). FK 위반은 저장소 테스트로 확인한다.
- `shedlock`은 ShedLock 라이브러리가 쓰는 테이블이라 엔티티가 없다. 그래서 로컬 `create`에서는 생기지 않는다 (ShedLock 도입 시 로컬 생성 방법을 정한다). 형식은 `ShedlockTableTest`가 확인한다.
- 앱이 만든 UUID(`client_id`)는 Kotlin `UUID` → `BINARY(16)`. 별도 설정 없이 매핑된다.
- 초기 종목 사전은 `docs/data/*.csv`(free-exercise-db에서 고른 종목)가 원본이다. 바꿀 때는 CSV를 고치고 `python3 scripts/generate_exercise_seed.py`로 `V3__seed_exercises.sql`을 다시 만든다 (운영 적용 후에는 새 버전으로 추가). 로컬은 `application-local.yml`의 `spring.sql.init`이 같은 V3 파일을 실행한다. 운영 배포 후 종목을 V4 이후로 추가하면 `spring.sql.init.data-locations`에도 그 파일을 추가해야 로컬에 반영된다. `ExerciseSeedTest`가 DB 내용을 CSV와 통째로 비교한다.
- 종목 사진은 앱 에셋 `app/assets/exercises/<code>.jpg`(free-exercise-db의 시작 자세 사진, 가로 240px)다. CSV에 종목을 더하면 `python3 scripts/fetch_exercise_images.py`(macOS `sips` 사용)로 받는다. 앱 `exercise_thumb_test`가 CSV의 모든 종목 사진이 에셋에 있는지 확인한다. 사진이 없는 종목(사용자 종목 등)은 `ExerciseThumb`가 운동 아이콘을 보여 준다.
- 맨몸 종목은 `exercise_equipment` 행이 없다 (장비와 관계없이 항상 후보). 종목 조회는 다른 모듈에서 `ExerciseService`를 통해서만 한다.
- 회원이 만든 종목(014)은 같은 `exercise` 테이블에 `owner_user_id`로 둔다. **회원에게 보이는 종목 조회는 모두 `owner_user_id IS NULL OR owner_user_id = :userId` 조건을 건다** (빠뜨리면 남의 종목이 보이고 기록된다). 그래서 `ExerciseService`의 조회·후보·활성 id는 회원 id를 받는다.
  - 만들기는 락 없이 DB 유니크 `(owner_user_id, client_id)`·`(owner_user_id, name_key)`로 재시도·같은 이름을 막고, 위반하면 이긴 쪽 기준으로 응답한다. 활성 100개 상한은 대략적인 선이다 (동시 요청 시 조금 넘을 수 있음). 속도 제한(회원당 1분에 10개)은 Redis가 아니라 DB에서 "최근 1분 동안 만든 행 수"를 세어, 행을 만들기 직전에 확인한다.
  - 통합 테스트가 만든 회원 종목은 롤백되지 않으므로 `ExerciseSeedTest`는 공용 종목만 CSV와 비교한다.
  - Redis에 회원 id로 키를 만드는 기능은 테스트에서 주의한다: 테스트 DB는 실행마다 비워져 회원 id가 다시 쓰이는데 Redis 키는 남아 있어, 새 회원이 이전 실행의 값을 물려받는다.

## 테스트 작성 규칙

모든 테스트는 **Given-When-Then**을 지켜서 작성한다.

- 테스트 메서드 본문을 `// given`, `// when`, `// then` 주석으로 3구간 구분한다. 각 구간은 빈 줄로 분리한다.
- `given`: 테스트 대상과 협력 객체 준비, Mockk 스텁 설정.
- `when`: 검증하려는 동작 단 한 번 호출. 여러 동작을 한 when에 넣지 않는다.
- `then`: 결과 검증(assertion) 및 필요한 경우 `verify`(Mockk) 호출.
- 테스트 함수명은 백틱을 사용한 한글 문장으로, "어떤 상황에서 무엇을 한다"가 드러나게 짓는다.
  예: `` fun `같은 FCM 토큰을 두 번 저장하면 유니크 제약 위반 예외가 난다`() ``
- 하나의 테스트는 하나의 시나리오만 검증한다 (then에서 서로 다른 관심사를 여러 개 assert하지 않는다).
- Mock은 Mockk(`mockk()`, `every`, `verify`)를 사용하고, `spring-boot-starter-test`의 Mockito는 쓰지 않는다.
- 저장소·제약 테스트는 `@RepositoryTest`(`src/test/kotlin/com/fitness/support/`)를 붙인다. 로컬 MySQL의 `fitness_test`에 Flyway를 적용해 실제 제약으로 검증하고, 테스트마다 롤백된다. 픽스처는 `support/UserFixtures` 같은 객체에 둔다.
- API 테스트는 `@IntegrationTest`(`support/`)를 붙인다. 앱 전체를 띄워 MockMvc(Kotlin DSL `mockMvc.get {}`)로 요청하고, DB 설정은 `@RepositoryTest`와 같다.
  - **롤백하지 않는다** (동시성 테스트와 실제 커밋 동작을 확인하기 위해). 대신 테스트마다 고유한 값(`AuthTestSupport.uniqueDevId()` 등)으로 데이터를 만들어 서로 영향을 주지 않게 한다.
  - 인증이 필요한 API는 `mockMvc.loginAsDev(objectMapper)`로 받은 access를 `Authorization: Bearer` 헤더에 넣는다 (`support/AuthTestSupport`).
  - 종목 사전처럼 **여러 테스트가 같이 보는 기준 데이터**를 통합 테스트에서 추가하면 `finally`에서 직접 지운다. 남기면 `ExerciseSeedTest`(종목 사전을 CSV와 통째로 비교)가 실행 순서에 따라 실패한다: Flyway clean은 테스트 컨텍스트가 처음 뜰 때만 돌고 컨텍스트는 재사용되므로, 로컬에서 통과해도 CI에서 깨질 수 있다.

```kotlin
@Test
fun `같은 FCM 토큰을 두 번 저장하면 유니크 제약 위반 예외가 난다`() {
    // given
    val userId = userRepository.saveAndFlush(UserFixtures.user()).id!!
    deviceTokenRepository.saveAndFlush(DeviceToken(userId, "fcm-token-1", Platform.ANDROID, now))

    // when & then
    assertThrows<DataIntegrityViolationException> {
        deviceTokenRepository.saveAndFlush(DeviceToken(userId, "fcm-token-1", Platform.IOS, now))
    }
}
```

## 앱 (`app/`, Flutter)

서버와 같은 저장소의 `app/` 폴더. 첫 플랫폼은 iOS(시뮬레이터). 계획은 `docs/plans/008-app-skeleton-login.md`, 디자인 기준은 `docs/design/`(다크 + 라임 레퍼런스 이미지, 화면 흐름 프로토타입).

- Flutter **3.50.0** (Dart 3.14). CI도 같은 버전을 쓴다 (`.github/workflows/ci.yml`의 `app` 작업). 올리면 둘 다 바꾼다.
- Flutter 3.50부터 Material 위젯은 `package:material_ui/material_ui.dart`에서 가져온다 (`package:flutter/material.dart` 아님).
- 상태 관리 Riverpod 3 (코드 생성 없이 `Provider`·`Notifier`·`AsyncNotifier`를 손으로 정의), HTTP Dio, 화면 이동 go_router, 토큰은 Keychain(flutter_secure_storage).

### 명령어 (`app/`에서)

```bash
flutter run --dart-define-from-file=config/local.json   # 시뮬레이터 실행 (로컬 서버 8080 필요)
TZ=Asia/Seoul flutter test                               # 전체 테스트 (시간대 고정, CI·훅과 같음)
flutter test test/router_test.dart                       # 파일 단위
flutter analyze                                          # 정적 분석 (훅·CI와 같은 규칙)
```

### 설정 값 (커밋 금지)
- `config/local.json`: Dart 쪽 값 (서버 주소, 카카오 앱 키, 구글 iOS 클라이언트 ID, 개발용 로그인). 예시는 `config/example.json`.
- `ios/Flutter/Secrets.xcconfig`: iOS 네이티브 쪽 값 (카카오·구글 URL 스킴, `GIDClientID`). 예시는 `Secrets.example.xcconfig`. 같은 키를 두 파일에 맞춰 적는다.
- 개발용 로그인(`DEV_LOGIN_ENABLED`)은 서버도 로컬 설정(`fitness.auth.dev-login.enabled`)일 때만 받는다. 키 없이 흐름을 확인할 때 쓴다.

### 구조
```
lib/
├── main.dart, app.dart, router.dart   # 시작, 테마, 화면 경로와 로그인 상태별 이동
├── core/                              # 기능에 속하지 않는 공통 (config, network, theme, widgets)
└── features/<기능>/                    # auth, onboarding, me, shell, workout ... (서버 모듈처럼 기능별)
    ├── data/          # 서버 API·SDK 호출, 보관소
    ├── domain/        # 모델, 상태(Notifier)
    └── presentation/  # 화면
```
- `core`는 `features`에 의존하지 않는다. 다른 기능의 서버 호출은 그 기능의 provider로 한다 (예: 인증이 필요한 API는 `features/auth/data/auth_dio.dart`의 `authDioProvider`).
- 서버 에러는 `toAppException`으로 `AppException`(ApiException·NetworkException·SessionExpiredException·UnknownApiException)으로 바꾸고, 화면은 문구가 아니라 `code`로 분기한다.
- 운동 기록(012)은 기기 SQLite(sqflite)가 기준이다. 화면은 `WorkoutRecorder`만 부르고, 기록기는 기기에 "전송 대기"로 쓴 뒤 `SyncEngine.schedule()`만 한다. 서버로 보내는 것은 `SyncEngine`뿐이다 (한 번에 하나, 2초 모아서 100건씩, 실패하면 2→60초 간격).
  - 전송 완료(SYNCED)는 보낼 때의 `client_updated_at`이 그대로인 행만 바꾼다 (보내는 사이 고친 값을 묻지 않게). 수정 시각은 항상 이전보다 커지게 한다 (같으면 +1µs).
  - 시각은 UTC 마이크로초 정수, 무게·RPE는 소수 문자열로 저장한다. 스키마를 바꾸면 `workoutDbVersion`을 올리고 `onUpgrade`를 더한다.
  - 기록기는 쓰기를 차례로 하고(`_serial`), 무게·횟수·RPE를 서버와 같은 범위로 검사한다. 전송 엔진은 연결 실패·5xx만 다시 시도하고, 400은 그 묶음을 실패로, 다른 4xx는 멈춘다.
  - 기기 기록의 주인(`meta.owner_user_id`, access 토큰의 sub)과 로그인 회원이 다르면 기기 기록을 지운다 (`WorkoutStore.claimOwner`).
  - 기록 화면(013)의 상태는 `WorkoutSessionController` 하나가 가진다. 줄 동작은 목록 위치가 아니라 줄 이름표(`SetRow.key`)로 줄을 찾는다 (동작은 차례로 처리돼 그사이 다른 종목을 볼 수 있다). 종목 순서는 `SessionExercise.exerciseOrder`에 저장된 값을 쓴다 (목록 위치와 다를 수 있다).
  - 마지막 기록에서 12시간이 지난 운동은 이어서 열지 않고 자동으로 마친다 (`WorkoutRecorder.staleAfter`).
  - 테스트는 `sqflite_common_ffi`의 메모리 DB(`TestDeps`가 기본으로 끼움)와 바로 끝나는 `FakeDelay`(`syncDelayProvider`)를 쓴다. 전송 엔진을 거치지 않을 테스트는 `CountingSyncEngine`으로 바꾼다.
- 토큰 갱신은 `AuthInterceptor` + `TokenRefresher`만 한다. 동시에 만료돼도 갱신 요청은 한 번만 나간다 (refresh는 한 번만 쓸 수 있음). 다른 곳에서 `/auth/refresh`를 직접 부르지 않는다.

### 테스트
- 서버와 같은 Given-When-Then: 본문을 `// given` `// when` `// then`으로 나누고, 이름은 한글 문장 (`test('...한다', ...)`, `testWidgets(...)`).
- 가짜 객체는 mocktail (Mockk와 같은 역할). 서버는 `test/support/fake_http_adapter.dart`, 소셜 SDK는 `FakeSocialLoginClient`, Keychain은 `MemoryTokenStorage`로 바꾼다. 앱 전체는 `pumpTestApp(tester, TestDeps(...))`로 띄운다.
- 여러 값을 한 번에 비교할 때 레코드 `(a, b)`를 쓰면 `==`로 비교된다. Finder나 `isA` 같은 매처는 레코드에 넣지 말고 `expect`를 나눈다.
- Riverpod 3은 실패한 provider를 기본으로 약 38초간 자동 재시도한다. 앱과 테스트 모두 `core/network/retry_policy.dart`의 `appRetry`(AppException은 재시도 안 함)를 쓴다. 단위 테스트는 `TestDeps.container()`로 만든다.
- 테스트는 `TZ=Asia/Seoul`로 돈다 (서버 테스트와 같은 이유). 시간 값 테스트에는 UTC와 한국 시간에서 날짜가 갈리는 값을 쓴다.
- 지금 시각은 `DateTime.now()`가 아니라 `core/time/clock.dart`의 `clockProvider`로 읽는다 (서버의 `Clock` 빈과 같은 역할). 기기 시간대 이름(IANA)은 `deviceTimeZoneProvider`(flutter_timezone, 실패 시 Asia/Seoul). `TestDeps`가 둘 다 고정값으로 바꿔 끼운다 (`now`, `timeZoneReader`).
- 레코드 안의 `List`는 `==`로 비교되지 않는다 (같은 내용이어도 다르다고 나옴). 목록은 `join`한 문자열로 바꿔 넣거나 `expect`를 나눈다.

## Git 커밋 규칙
- 커밋 메시지는 **한글로 작성**한다.
- 작업을 시작할 때 `main`을 최신으로 맞추고 `<종류>/<작업>` 브랜치(`feat/`, `fix/`, `docs/`, `ci/`, `chore/`)를 만든다. 구현·리뷰 반영·ai-log 커밋을 모두 그 브랜치에 한다.
- push와 PR 생성은 사용자가 한다 (이 세션에는 GitHub 인증이 없다). Claude는 커밋까지 하고 PR 링크(`https://github.com/kcsc2217/fit-connect/compare/main...<브랜치>`)를 안내한다.
- `main`은 보호 규칙으로 PR + CI `test` 통과(최신 `main` 기준)가 있어야 머지된다. 머지는 Squash and merge.

## 인증 (ADR 0004·0005, 계획 006·007)
- 모든 경로는 기본이 "인증 필요"다. 공개 경로는 `user/security/SecurityConfig`의 `PUBLIC_PATHS`에만 추가한다. 인증 없이 없는 경로를 부르면 404가 아니라 401이다.
- 컨트롤러는 `@AuthenticationPrincipal userId: Long`으로 사용자를 받고, 서비스에는 `Long`만 넘긴다 (Spring Security 타입을 서비스로 넘기지 않는다).
- 401·403은 필터 단계에서 나므로 `GlobalExceptionHandler`를 거치지 않는다. 같은 형식은 `common.exception.problemDetail()`과 `ProblemDetailWriter`가 맞춘다.
- 서명 키: 운영은 환경변수 `JWT_SECRET`(Base64, 디코드 후 32바이트 이상). 비어 있으면 앱이 시작하지 않는다. 로컬은 미커밋 `application-local.yml`의 `fitness.jwt.secret`.
- 개발용 로그인(`provider: DEV`, token 값이 곧 소셜 ID)은 `fitness.auth.dev-login.enabled=true`일 때만 켜진다. 이 설정은 `application-local.yml`과 `application-test.yml`에만 둔다. 프로파일 조건으로 바꾸지 않는다 (기본 활성 프로파일이 local이라 운영에서 열릴 수 있다).
- 카카오·구글 로그인은 앱이 받은 id_token을 `user/client/OidcIdTokenVerifier`가 공개키로 검증한다. 공개키 소스는 `OidcJwtDecoders`에서 Nimbus `JWKSourceBuilder`로 직접 조립한다 (Spring 기본 빌더는 모르는 kid마다 제한 없이 다시 받는다). 캐시·제한·타임아웃 값은 `OidcProviderSettings` 한곳에 있다.
  - 토큰 문제는 401 `INVALID_SOCIAL_TOKEN`, 공개키를 받지 못하면 503 `SOCIAL_LOGIN_UNAVAILABLE`이다. Nimbus는 실패한 받기도 다시 받기 제한 횟수로 세므로, `RateLimitReachedException`만으로 401을 주지 않고 `FailureTrackingJWKSetSource`의 마지막 받기 결과로 나눈다.
- 운영 배포에는 허용 aud 환경변수 `KAKAO_APP_KEYS`(카카오 앱 키), `GOOGLE_CLIENT_IDS`(구글 클라이언트 ID)가 필요하다. 쉼표로 여러 개. 비어 있으면 그 소셜 로그인은 400 `UNSUPPORTED_PROVIDER`다. 서버에서 카카오·구글 공개키 주소로 나가는 HTTPS가 열려 있어야 한다.
- 소셜 로그인 테스트는 실제 카카오·구글에 연결하지 않는다. 통합 테스트는 `support/FakeOidcProviders`(가짜 공개키 서버, `@IntegrationTest`가 자동 연결)의 키로 `support/IdTokens.sign(...)`한 토큰을 쓴다.
- KDoc·주석 안에 `/**` 같은 경로 글롭을 쓰면 Kotlin은 주석이 중첩된 것으로 보고 컴파일에 실패한다. 주석에서는 글롭을 풀어 쓴다.

## 로컬 실행 환경
- 인프라: MySQL, Redis — 둘 다 로컬에 직접 설치되어 있음 (Docker 미사용). 접속 정보(계정/비밀번호)는 `application-local.yml`(gitignore 대상, 커밋 금지)에 각자 설정.
- Redis는 `brew services`가 이 macOS에서 프로세스를 못 띄우는 이슈가 있어 `redis-server /opt/homebrew/etc/redis.conf --daemonize yes`로 수동 기동한다.
- 설정은 세 겹이다.
  - `application.yml`(커밋): 운영 기준. Flyway 켬, `ddl-auto=validate`, 시각 UTC. 기본 활성 프로파일은 `local`.
  - `application-local.yml`(미커밋, jar에서 제외): `fitness` DB 접속 정보, `ddl-auto=create`, Flyway 끔, 초기 종목 시드 실행(`spring.jpa.defer-datasource-initialization: true`, `spring.sql.init.mode: always`, `spring.sql.init.encoding: UTF-8`, `spring.sql.init.data-locations: classpath:db/migration/V3__seed_exercises.sql`).
  - `src/test/resources/application-test.yml`(커밋): `fitness_test` DB(없으면 자동 생성), Flyway + validate. 테스트는 `local,test` 프로파일로 떠서 계정은 local 설정을 그대로 쓴다. DB 이름이 `_test`로 끝나지 않으면 clean 전에 멈춘다.
  - 테스트 JVM은 항상 `Asia/Seoul` 시간대로 돈다 (UTC 장비에서 시간대 버그가 숨지 않게).
  - **local에 추가한 설정은 테스트에도 상속된다.** 테스트에 맞지 않는 설정(시드 실행 등)은 `application-test.yml`에서 꺼야 한다. 그래서 테스트는 `spring.sql.init.mode: never`, `defer-datasource-initialization: false`로 Flyway만 쓴다.
- 테스트와 종료 시 테스트 훅은 로컬 MySQL이 켜져 있어야 통과한다. `@IntegrationTest`는 Redisson이 시작할 때 Redis에 연결하므로 로컬 Redis도 켜져 있어야 한다.
- 로컬·테스트 JDBC URL에는 `useSSL=false&allowPublicKeyRetrieval=true`를 둔다. 없으면 MySQL 비밀번호를 바꾼 직후 `Public Key Retrieval is not allowed`로 접속이 실패하고, 앱에서는 `Unable to determine Dialect without JDBC metadata`로 보인다.
- `gradle.properties`가 아니라 `~/.gradle/gradle.properties`(전역, 미커밋)의 `org.gradle.java.home`이 Homebrew JDK 21을 가리킨다 — 로컬 JDK가 25뿐이라 Gradle 8.10 데몬 구동용으로 별도 지정한 것.
