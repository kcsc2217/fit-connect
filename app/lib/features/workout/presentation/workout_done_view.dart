import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/core/widgets/app_card.dart';
import 'package:trainer_ssaem/core/widgets/primary_button.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 운동 완료 화면: 세트 수, 운동 시간, 볼륨 (기기에서 계산, 완료 세트만).
/// PR 표시·난이도 피드백은 다음 기능에서 더한다 (명세 범위)
class WorkoutDoneView extends StatelessWidget {
  const WorkoutDoneView({
    required this.summary,
    required this.onDone,
    super.key,
  });

  final SessionSummary summary;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final volume = summary.volumeKg;
    final (volumeValue, volumeUnit) = volume >= 1000
        ? ((volume / 1000).toStringAsFixed(1), '톤 볼륨')
        : (_trim(volume), 'kg 볼륨');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('오늘 운동 끝!', style: text.headlineMedium),
            const SizedBox(height: 8),
            Text(
              '기록은 휴대폰에 저장됐고, 연결되면 자동으로 보내요.',
              style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 28),
            AppCard(
              child: Row(
                children: [
                  _Stat(value: '${summary.setCount}', unit: '세트'),
                  _Stat(value: '${summary.duration.inMinutes}', unit: '분'),
                  _Stat(value: volumeValue, unit: volumeUnit),
                ],
              ),
            ),
            const Spacer(),
            PrimaryButton(label: '완료', onPressed: onDone),
          ],
        ),
      ),
    );
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.unit});

  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(value, style: text.headlineMedium),
          const SizedBox(height: 4),
          Text(
            unit,
            style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
