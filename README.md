# 나만의 트레이너 쌤 (Traffic-Gym)

내 신체 정보와 운동 기록을 아는 AI 트레이너가, 내가 정한 시각에 오늘의 운동과 식단을 짜서 알려주는 모바일 앱입니다. 이 저장소에 **백엔드(Kotlin·Spring Boot)**와 **앱(Flutter, `app/`)**이 함께 있습니다.

## 진행 상황

1차 완성 기준은 핵심 루프(**오늘의 루틴 → 세트 기록 → 다음 루틴 반영**)입니다 ([PRD v2.2](docs/prd.md) 6장).

| 단계 | 내용 | 상태 |
| --- | --- | --- |
| 001~004 | 전체 모듈 엔티티와 마이그레이션(Flyway V1~V6), 초기 종목 사전 65개 | ✅ |
| 005 | 공통 에러 응답(ProblemDetail + `code`), 통합 테스트 기반 | ✅ |
| 006·007 | 인증: JWT 발급·갱신·로그아웃, 카카오·구글 id_token 검증 | ✅ |
| 008 | 앱 뼈대: 로그인 → 메인 탭 → 내 정보 (iOS, 카카오·구글 실제 로그인 확인) | ✅ |
| 009·010 | 온보딩: 프로필 제출·조회 API, 앱 3단계 입력 화면 | ✅ |
| 011 | 운동 기록 서버: 묶음 동기화·종목 조회 API | ✅ |
| 012 | 운동 기록 앱: 기기 저장소(SQLite), 자동 전송, 종목 사전 (화면 없음) | ✅ |
| 013 | 운동 기록 앱: 종목 고르기, 세트 기록·휴식 타이머, 완료 화면, 연결 끊김 안내 | ✅ |
| 014 | 사용자 종목 서버: 내 종목 만들기·지우기, 조회·동기화·후보에 "공용 + 내 종목" | ✅ |
| 이후 | 사용자 종목 앱(015) → 세션 종료 집계(PR·주간 볼륨) → 오늘의 운동(서버 규칙 + LLM) → 실사용자 검증 → 알림 | 예정 |

단계별 계획과 구현 중 바뀐 점은 [docs/plans/](docs/plans), 작업 시간·리뷰 지적 수는 [docs/ai-log.md](docs/ai-log.md)에 있습니다.

## 지금 있는 API

모든 경로는 기본으로 인증(`Authorization: Bearer <access>`)이 필요합니다. 성공 응답은 DTO 그대로, 에러는 ProblemDetail + `code`입니다 ([ADR 0003](docs/decisions/0003-error-response-format.md)).

| 메서드 | 경로 | 설명 |
| --- | --- | --- |
| POST | `/api/v1/auth/login` | 소셜 로그인(카카오·구글 id_token, 로컬은 개발용 `DEV`) → access·refresh 발급 |
| POST | `/api/v1/auth/refresh` | refresh 교체 발급 (한 번만 사용 가능) |
| POST | `/api/v1/auth/logout` | refresh 폐기 |
| GET | `/api/v1/users/me` | 내 정보 (닉네임, 상태 `ONBOARDING`/`ACTIVE`, 연결된 소셜) |
| PUT | `/api/v1/users/me/profile` | 온보딩 제출(덮어쓰기). `ONBOARDING`이면 `ACTIVE`로 |
| GET | `/api/v1/users/me/profile` | 내 프로필 |
| POST | `/api/v1/workouts/sync` | 운동 기록 묶음 동기화 (011) |
| GET | `/api/v1/exercises` | 종목 사전: 공용 + 내 종목 (011, 014) |
| POST | `/api/v1/exercises` | 내 종목 만들기 (014, 같은 clientId 재시도는 처음 것) |
| DELETE | `/api/v1/exercises/{id}` | 내 종목 지우기 (014, 비활성화) |

로컬 실행 중에는 Swagger UI(`http://localhost:8080/swagger-ui/index.html`)에서 요청 모양을 볼 수 있습니다.

## 설계 핵심

- **숫자는 서버 규칙이 계산합니다.** 무게·세트·반복 수·칼로리는 서버가 정하고, LLM은 종목 구성·순서·문구만 만듭니다. LLM에는 SQL로 거른 후보 종목만 넘기고, 응답은 검증을 통과해야 저장합니다(실패하면 기본 루틴).
- **오프라인 우선 기록.** 앱이 기기에 먼저 저장하고 연결되면 최대 100건씩 보냅니다. 서버는 `(user_id, client_id)` 유니크로 같은 기록을 한 번만 저장하고, 수정 시각이 더 새로운 쪽이 이깁니다(last-write-wins, 삭제는 tombstone).
- **동시성은 Redis + DB 유니크.** 같은 회원의 동기화는 Redis 락으로 줄 세우고, DB 유니크 제약을 최후 안전망으로 둡니다. 서버 메모리에는 상태를 두지 않습니다.
- **시각은 UTC.** `Instant`(UTC) 저장, 사용자 기준 날짜·시각은 사용자 시간대로 계산합니다 ([ADR 0002](docs/decisions/0002-utc-instant.md)).
- **모듈러 모놀리스.** `com.fitness.<모듈>.<레이어>` (user, workout, routine, notification, llm, challenge, analytics). 모듈 사이는 Service로만 참조합니다.

## 기술 스택

| 영역 | 사용 기술 |
| --- | --- |
| 서버 | Kotlin 1.9.25, JDK 21, Spring Boot 3.3.3, Gradle 8.10 (Kotlin DSL) |
| 데이터 | MySQL 8 (JPA·QueryDSL·Flyway, 동기화는 JdbcTemplate), Redis (Redisson) |
| 운영 | Actuator·Micrometer(Prometheus), springdoc-openapi |
| 서버 테스트 | JUnit5, Mockk, AssertJ, MockMvc 통합 테스트(실제 MySQL·Redis) |
| 앱 | Flutter 3.50 (Dart 3.14), Riverpod 3, Dio, go_router, flutter_secure_storage, 카카오·구글 로그인 SDK |
| 앱 테스트 | flutter_test, mocktail |
| CI | GitHub Actions (서버 `./gradlew test`, `app/` 변경 시 `flutter analyze` + `flutter test`) |

## 로컬 실행

### 서버

1. MySQL 8과 Redis를 로컬에 설치하고 켭니다.
2. `src/main/resources/application-local.yml`(git에 포함되지 않음)에 다음을 넣습니다.
   - DB(`fitness`)·Redis 접속 정보
   - `fitness.jwt.secret`: Base64 서명 키 (예: `openssl rand -base64 48`)
   - `fitness.auth.dev-login.enabled: true`: 소셜 키 없이 개발용 로그인
   - (선택) `fitness.auth.kakao.audiences`, `fitness.auth.google.audiences`: 카카오 네이티브 앱 키, 구글 iOS 클라이언트 ID
3. 실행합니다.

```bash
./gradlew bootRun
```

```bash
./gradlew test
```

로컬은 `ddl-auto=create`라 서버를 다시 켜면 DB가 새로 만들어집니다. 자세한 설정은 [CLAUDE.md](CLAUDE.md) "로컬 실행 환경"에 있습니다.

### 앱 (iOS 시뮬레이터)

1. Flutter 3.50과 Xcode를 설치합니다.
2. 설정 파일을 만듭니다 (둘 다 git에 포함되지 않음).
   - `app/config/local.json`: [`app/config/example.json`](app/config/example.json)을 복사해 채움 (서버 주소, 카카오·구글 키, 개발용 로그인)
   - `app/ios/Flutter/Secrets.xcconfig`: `Secrets.example.xcconfig`를 복사해 채움 (URL 스킴용 키)
3. 서버를 켠 상태에서 실행합니다.

```bash
cd app && flutter run --dart-define-from-file=config/local.json
```

```bash
cd app && TZ=Asia/Seoul flutter test
```

## 개발 방식

모든 작업은 **명세 → 계획(승인) → 테스트 먼저 → 구현 → 리뷰 → 성능 확인 → 기록** 순서로 진행합니다 ([docs/workflow.md](docs/workflow.md)). Claude Code 스킬(`/spec`, `/plan-feature`, `/new-api`, `/review-change`)과 훅(수정 직후 컴파일·분석, 작업 종료 시 테스트)이 각 단계를 돕습니다. 작업마다 브랜치를 만들고 PR + CI 통과 후 머지합니다.

## 문서

| 문서 | 내용 |
| --- | --- |
| [docs/prd.md](docs/prd.md) | 요구사항 (PRD v2.2) |
| [docs/specs/](docs/specs) | 기능 명세 (인증, 앱 뼈대, 온보딩, 운동 기록) |
| [docs/plans/](docs/plans) | 단계별 구현 계획과 변경 이력 |
| [docs/decisions/](docs/decisions) | 결정 기록(ADR): 스키마 관리, UTC, 에러 응답, 토큰, 소셜 로그인 |
| [docs/db-schema.md](docs/db-schema.md) | DB 스키마 (1차 오픈) |
| [docs/architecture.md](docs/architecture.md) | 아키텍처 |
| [docs/traffic-design.md](docs/traffic-design.md) | 트래픽 설계 |
| [docs/design/](docs/design) | 화면 디자인 레퍼런스와 프로토타입 |
| [docs/workflow.md](docs/workflow.md) | 개발 작업 절차 (AI 개발 체계) |
| [docs/ai-log.md](docs/ai-log.md) | AI 개발 기록 (작업 시간, 훅이 잡은 오류, 리뷰 지적) |
| [CLAUDE.md](CLAUDE.md) | 코드 규칙, 개발 명령어, 로컬 환경 |

## 데이터 출처

- 초기 종목 사전과 종목 사진: [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (Unlicense, 퍼블릭 도메인). 사진은 `python3 scripts/fetch_exercise_images.py`로 받아 `app/assets/exercises/<종목 code>.jpg`에 둔다.
- 한글 글꼴: Pretendard (SIL OFL 1.1)
