import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/core/widgets/choice_chips.dart';
import 'package:trainer_ssaem/core/widgets/primary_button.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_controller.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_state.dart';
import 'package:trainer_ssaem/features/workout/presentation/exercise_thumb.dart';
import 'package:trainer_ssaem/features/workout/presentation/labels.dart';
import 'package:trainer_ssaem/features/workout/presentation/rest_timer_bar.dart';
import 'package:trainer_ssaem/features/workout/presentation/set_row_tile.dart';
import 'package:trainer_ssaem/features/workout/presentation/sync_notice.dart';
import 'package:trainer_ssaem/features/workout/presentation/workout_done_view.dart';

/// 운동 기록 화면 (프로토타입 `session()`). 탭 밖 전체 화면.
/// 닫기(X)는 운동을 끝내지 않고 오늘 탭으로 간다 (오늘 탭에서 이어서 기록).
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({super.key});

  /// 종목 고르기 경로 (router.dart와 같은 값)
  static const pickerPath = '/workout/exercises';

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen> {
  /// 고른 종목이 없을 때 종목 고르기를 한 번만 자동으로 띄운다
  bool _askedPicker = false;

  WorkoutSessionController get _controller =>
      ref.read(workoutSessionControllerProvider.notifier);

  Future<void> _pickExercise() async {
    final item = await context.push<ExerciseItem>(WorkoutScreen.pickerPath);
    if (item != null) await _controller.addExercise(item);
  }

  void _close() => context.go('/today');

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workoutSessionControllerProvider);
    return Scaffold(
      body: switch (state) {
        AsyncData(:final value) => _content(value),
        AsyncError() => _failed(),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _content(WorkoutViewState s) {
    final summary = s.summary;
    if (summary != null) {
      return WorkoutDoneView(summary: summary, onDone: _close);
    }
    if (s.exercises.isEmpty && !_askedPicker) {
      _askedPicker = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickExercise();
      });
    }
    final text = Theme.of(context).textTheme;
    final ex = s.currentExercise;
    return SafeArea(
      child: Column(
        children: [
          _topBar(s),
          Expanded(
            // 숫자 키패드에는 닫기 키가 없다: 빈 곳을 누르거나 목록을 끌면 닫는다 (온보딩과 같은 방식)
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusScope.of(context).unfocus(),
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                children: [
                  if (s.exercises.length > 1) ...[
                    ChoiceChips<int>(
                      options: [
                        for (final (i, e) in s.exercises.indexed)
                          (i, e.item.nameKo),
                      ],
                      selected: {s.current},
                      onTap: _controller.select,
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (ex == null)
                    _emptyExercise(text)
                  else
                    ..._exercise(s, ex, text),
                  const SizedBox(height: 12),
                  const SyncNotice(),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: PrimaryButton.outlined(
                    label: '종목 추가',
                    onPressed: _pickExercise,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: PrimaryButton(
                    label: '운동 마치기',
                    onPressed: _controller.finish,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar(WorkoutViewState s) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
    child: Row(
      children: [
        IconButton(
          tooltip: '닫기',
          icon: const Icon(Icons.close_rounded),
          onPressed: _close,
        ),
        const Spacer(),
        if (s.exercises.isNotEmpty)
          Text(
            '${s.current + 1} / ${s.exercises.length} 종목',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textSecondary),
          ),
      ],
    ),
  );

  List<Widget> _exercise(
    WorkoutViewState s,
    SessionExercise ex,
    TextTheme text,
  ) {
    // 큰 무게: 아직 안 한 첫 세트 (다 했으면 마지막 세트)
    final next =
        ex.rows.where((r) => !r.completed).firstOrNull ?? ex.rows.lastOrNull;
    final restEndsAt = s.restEndsAt;
    return [
      Row(
        children: [
          ExerciseThumb(code: ex.item.code, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ex.item.nameKo, style: text.headlineMedium),
                const SizedBox(height: 4),
                Text(
                  exerciseSubtitle(ex.item.bodyPart, ex.item.loadType),
                  style: text.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            (next?.weightText.isNotEmpty ?? false) ? next!.weightText : '-',
            style: text.displayMedium?.copyWith(color: AppColors.lime),
          ),
          const SizedBox(width: 6),
          Text(
            'kg',
            style: text.titleLarge?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        '세트를 마치면 오른쪽을 눌러 기록해요.',
        style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 16),
      for (final (i, row) in ex.rows.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Dismissible(
            key: ValueKey('row-${row.key}'),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.error,
              ),
            ),
            onDismissed: (_) => _controller.deleteRow(row.key),
            child: SetRowTile(
              key: ValueKey('tile-${row.key}'),
              index: i,
              row: row,
              onWeight: (v) => _controller.editRow(row.key, weight: v),
              onReps: (v) => _controller.editRow(row.key, reps: v),
              onToggle: () => _controller.toggleComplete(row.key),
            ),
          ),
        ),
      TextButton.icon(
        onPressed: _controller.addSet,
        icon: const Icon(Icons.add_rounded),
        label: const Text('세트 추가'),
      ),
      if (restEndsAt != null) ...[
        const SizedBox(height: 8),
        RestTimerBar(
          endsAt: restEndsAt,
          totalSeconds: s.restTotalSec,
          onFinished: _controller.endRest,
        ),
      ],
    ];
  }

  Widget _emptyExercise(TextTheme text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48),
    child: Column(
      children: [
        Text('어떤 종목부터 할까요?', style: text.titleLarge),
        const SizedBox(height: 16),
        PrimaryButton(label: '종목 고르기', onPressed: _pickExercise),
      ],
    ),
  );

  Widget _failed() {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: '닫기',
                icon: const Icon(Icons.close_rounded),
                onPressed: _close,
              ),
            ),
            const Spacer(),
            Text('기록을 불러오지 못했어요', style: text.headlineSmall),
            const Spacer(flex: 2),
            PrimaryButton(
              label: '다시 시도',
              onPressed: () => ref.invalidate(workoutSessionControllerProvider),
            ),
          ],
        ),
      ),
    );
  }
}
