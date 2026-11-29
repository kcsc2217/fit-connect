import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database;
import 'package:trainer_ssaem/app.dart';
import 'package:trainer_ssaem/core/config/app_config.dart';
import 'package:trainer_ssaem/core/network/http_client.dart';
import 'package:trainer_ssaem/core/network/retry_policy.dart';
import 'package:trainer_ssaem/core/time/clock.dart';
import 'package:trainer_ssaem/core/time/delay.dart';
import 'package:trainer_ssaem/features/auth/data/social/social_login_client.dart';
import 'package:trainer_ssaem/features/auth/data/token_storage.dart';
import 'package:trainer_ssaem/features/auth/domain/auth_models.dart';
import 'package:trainer_ssaem/features/onboarding/data/device_time_zone.dart';
import 'package:trainer_ssaem/features/workout/data/workout_database.dart';

import 'fake_http_adapter.dart';
import 'memory_token_storage.dart';
import 'workout_db.dart';

/// 테스트가 바꿔 끼우는 협력 객체 묶음
class TestDeps {
  TestDeps({
    FakeHttpAdapter? adapter,
    MemoryTokenStorage? storage,
    this.clients,
    this.devLoginEnabled = false,
    DateTime? now,
    Future<String> Function()? timeZoneReader,
    this.extraOverrides = const [],
    FakeDelay? delay,
    Future<Database> Function()? openWorkoutDb,
    this.clock,
  }) : delay = delay ?? FakeDelay(),
       openWorkoutDb = openWorkoutDb ?? memoryWorkoutDb,
       adapter = adapter ?? FakeHttpAdapter(),
       now = now ?? DateTime.utc(2026, 11, 24, 3),
       timeZoneReader = timeZoneReader ?? (() async => 'Asia/Seoul'),
       storage = storage ?? MemoryTokenStorage();

  final FakeHttpAdapter adapter;
  final MemoryTokenStorage storage;

  /// 소셜 SDK 가짜. null이면 실제 socialLoginClientsProvider를 쓴다
  /// (설정에 따라 어떤 버튼이 보이는지 검증할 때. 키가 없어 SDK는 부르지 않는다)
  final Map<AuthProvider, SocialLoginClient>? clients;
  final bool devLoginEnabled;

  /// 지금 시각 (clockProvider). 기본은 고정 시각
  final DateTime now;

  /// 시간이 흐르는 시계가 필요한 테스트 (휴식 타이머). 있으면 [now] 대신 쓴다
  final DateTime Function()? clock;

  /// 기기 시간대 읽기 (실제 플러그인을 부르지 않는다)
  final Future<String> Function() timeZoneReader;

  /// 전송 엔진의 기다리기 (바로 끝남)
  final FakeDelay delay;

  /// 기기 운동 기록 DB. 기본은 테스트마다 새 메모리 DB (처음 읽을 때 연다)
  final Future<Database> Function() openWorkoutDb;

  /// 테스트마다 더 바꿔 끼울 provider (예: 예외를 던지는 API)
  final List<Override> extraOverrides;

  List<Override> get overrides => [
    appConfigProvider.overrideWithValue(
      AppConfig(apiBaseUrl: 'http://test', devLoginEnabled: devLoginEnabled),
    ),
    httpClientAdapterProvider.overrideWithValue(adapter),
    tokenStorageProvider.overrideWithValue(storage),
    if (clients != null) socialLoginClientsProvider.overrideWithValue(clients!),
    clockProvider.overrideWithValue(clock ?? () => now),
    timeZoneReaderProvider.overrideWithValue(timeZoneReader),
    syncDelayProvider.overrideWithValue(delay.call),
    workoutDatabaseProvider.overrideWith((ref) => openWorkoutDb()),
    ...extraOverrides,
  ];

  /// 단위 테스트용 컨테이너. 재시도 정책은 앱과 같다 (appRetry).
  ProviderContainer container() =>
      ProviderContainer.test(overrides: overrides, retry: appRetry);
}

/// 앱 전체를 띄우고 화면이 멈출 때까지 기다린다.
Future<void> pumpTestApp(WidgetTester tester, TestDeps deps) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: deps.overrides,
      retry: appRetry,
      child: const TrainerSsaemApp(),
    ),
  );
  await tester.pumpAndSettle();
}
