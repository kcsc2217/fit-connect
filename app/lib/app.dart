import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_theme.dart';
import 'package:trainer_ssaem/features/auth/domain/auth_controller.dart';
import 'package:trainer_ssaem/features/auth/domain/auth_state.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';
import 'package:trainer_ssaem/router.dart';

class TrainerSsaemApp extends ConsumerStatefulWidget {
  const TrainerSsaemApp({super.key});

  @override
  ConsumerState<TrainerSsaemApp> createState() => _TrainerSsaemAppState();
}

class _TrainerSsaemAppState extends ConsumerState<TrainerSsaemApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // 앱이 다시 앞으로 오면 기기에 쌓인 운동 기록을 보낸다 (계획 012)
    _lifecycle = AppLifecycleListener(onResume: _syncIfActive);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _syncIfActive() {
    if (ref.read(authControllerProvider).value is Active) {
      ref.read(syncEngineProvider).schedule();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 로그인 상태가 Active가 되면(앱 시작, 로그인, 온보딩 완료) 남은 운동 기록을 보낸다
    ref.listen(authControllerProvider, (previous, next) {
      if (next.value is Active && previous?.value is! Active) {
        ref.read(syncEngineProvider).schedule();
      }
    });
    return MaterialApp.router(
      title: '트레이너쌤',
      debugShowCheckedModeBanner: false,
      // 다크만 둔다 (기기 설정이 라이트여도 다크)
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
