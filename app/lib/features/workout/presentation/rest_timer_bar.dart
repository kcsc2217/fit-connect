import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/core/time/clock.dart';
import 'package:trainer_ssaem/features/workout/presentation/labels.dart';

/// 휴식 타이머. 남은 시간 = 끝나는 시각 - 지금 (clockProvider).
/// 1초마다 다시 계산하므로 앱이 백그라운드에 갔다 와도 맞다. 시간이 끝나면 [onFinished]
class RestTimerBar extends ConsumerStatefulWidget {
  const RestTimerBar({
    required this.endsAt,
    required this.totalSeconds,
    required this.onFinished,
    super.key,
  });

  final DateTime endsAt;
  final int totalSeconds;
  final VoidCallback onFinished;

  @override
  ConsumerState<RestTimerBar> createState() => _RestTimerBarState();
}

class _RestTimerBarState extends ConsumerState<RestTimerBar> {
  late final Timer _ticker;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void didUpdateWidget(RestTimerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.endsAt != widget.endsAt) _finished = false;
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)().toUtc();
    // 올림: 89.4초 남았으면 1:30으로 보인다
    final left = (widget.endsAt.difference(now).inMilliseconds / 1000).ceil();
    if (left <= 0 && !_finished) {
      _finished = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onFinished());
    }
    final text = Theme.of(context).textTheme;
    final ratio = widget.totalSeconds == 0
        ? 0.0
        : (left / widget.totalSeconds).clamp(0.0, 1.0);
    return Container(
      key: const Key('rest-timer'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.lime,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '쉬는 시간',
                  style: text.bodySmall?.copyWith(color: AppColors.onLime),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    color: AppColors.onLime,
                    backgroundColor: AppColors.onLime.withValues(alpha: 0.2),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            mmss(left),
            style: text.headlineSmall?.copyWith(
              color: AppColors.onLime,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          TextButton(
            onPressed: widget.onFinished,
            style: TextButton.styleFrom(foregroundColor: AppColors.onLime),
            child: const Text('건너뛰기'),
          ),
        ],
      ),
    );
  }
}
