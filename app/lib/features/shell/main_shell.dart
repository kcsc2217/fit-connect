import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/core/widgets/coming_soon_view.dart';
import 'package:trainer_ssaem/core/widgets/primary_button.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/presentation/sync_notice.dart';
import 'package:trainer_ssaem/router.dart';

/// 하단 탭 5개 (프로토타입: 오늘, 식단, 트레이너, 챌린지, 나)
class MainShell extends StatelessWidget {
  const MainShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const tabs = [
    (label: '오늘', icon: Icons.today_outlined, selected: Icons.today_rounded),
    (
      label: '식단',
      icon: Icons.restaurant_outlined,
      selected: Icons.restaurant_rounded,
    ),
    (
      label: '트레이너',
      icon: Icons.auto_awesome_outlined,
      selected: Icons.auto_awesome_rounded,
    ),
    (
      label: '챌린지',
      icon: Icons.emoji_events_outlined,
      selected: Icons.emoji_events_rounded,
    ),
    (
      label: '나',
      icon: Icons.person_outline_rounded,
      selected: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          // 이미 선택된 탭을 다시 누르면 그 탭의 첫 화면으로
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: [
          for (final tab in tabs)
            NavigationDestination(
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selected),
              label: tab.label,
            ),
        ],
      ),
    );
  }
}

/// "오늘" 탭. 오늘의 운동(루틴)은 다음 기능에서 채우고, 지금은 자유 기록으로 운동을 시작한다
class TodayTab extends ConsumerWidget {
  const TodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final active = ref.watch(activeSessionProvider).value;
    final pending = ref.watch(pendingCountProvider).value ?? 0;
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              children: [
                Text('오늘의 운동', style: text.headlineSmall),
                const SizedBox(height: 20),
                const ComingSoonCard(
                  description:
                      '알림 시각에 오늘의 운동을 알려드릴게요. 지금은 직접 종목을 골라 기록할 수 있어요.',
                  icon: Icons.fitness_center_rounded,
                ),
                const SizedBox(height: 12),
                const SyncNotice(),
                if (pending > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '전송 대기 $pending건',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: PrimaryButton(
              label: active == null ? '운동 시작' : '이어서 기록하기',
              onPressed: () => context.push(Routes.workout),
            ),
          ),
        ],
      ),
    );
  }
}

class DietTab extends StatelessWidget {
  const DietTab({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonView(
    title: '식단',
    description: '목표 칼로리에 맞는 메뉴를 추천해 드릴게요.',
    icon: Icons.restaurant_rounded,
  );
}

class CoachTab extends StatelessWidget {
  const CoachTab({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonView(
    title: 'AI 트레이너',
    description: '내 기록을 아는 트레이너에게 물어보세요.',
    icon: Icons.auto_awesome_rounded,
  );
}

class ChallengeTab extends StatelessWidget {
  const ChallengeTab({super.key});

  @override
  Widget build(BuildContext context) => const ComingSoonView(
    title: '챌린지',
    description: '함께 기록하며 30일을 채우는 챌린지예요.',
    icon: Icons.emoji_events_rounded,
  );
}
