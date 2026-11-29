import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/sync_engine.dart';

/// 연결이 끊겨 전송이 밀려 있을 때 안내 (명세 "앱: 동기화" 4, 프로토타입 문구).
/// 전송 엔진이 연결 실패로 다시 시도 중일 때만 보인다 (세트마다 깜빡이지 않게)
class SyncNotice extends ConsumerWidget {
  const SyncNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(syncOfflineProvider).value ?? false;
    final pending = ref.watch(pendingCountProvider).value ?? 0;
    if (!offline || pending == 0) return const SizedBox.shrink();
    return Container(
      key: const Key('sync-notice'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            color: AppColors.textSecondary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '연결이 끊겼어요. 기록은 휴대폰에 저장되고, 연결되면 자동으로 보내요. '
              '지금 $pending개가 전송을 기다리고 있어요.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
