import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/core/widgets/choice_chips.dart';
import 'package:trainer_ssaem/core/widgets/primary_button.dart';
import 'package:trainer_ssaem/features/workout/domain/exercise_catalog.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/presentation/exercise_thumb.dart';
import 'package:trainer_ssaem/features/workout/presentation/labels.dart';

/// 종목 사전 (서버에서 받아 기기에 저장, 못 받으면 저장본). 화면을 떠나면 버린다
final exerciseListProvider = FutureProvider.autoDispose<List<ExerciseItem>>(
  (ref) => ref.watch(exerciseCatalogProvider).load(),
);

/// 종목 고르기 (자유 기록). 이름 검색, 부위 필터. 고르면 그 종목을 돌려주며 닫힌다
class ExercisePickerScreen extends ConsumerStatefulWidget {
  const ExercisePickerScreen({super.key});

  @override
  ConsumerState<ExercisePickerScreen> createState() =>
      _ExercisePickerScreenState();
}

class _ExercisePickerScreenState extends ConsumerState<ExercisePickerScreen> {
  String _query = '';
  String? _bodyPart;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(exerciseListProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('종목 고르기')),
      body: SafeArea(
        child: switch (list) {
          AsyncData(:final value) when value.isNotEmpty => _list(value),
          AsyncLoading() => const Center(child: CircularProgressIndicator()),
          _ => _failed(),
        },
      ),
    );
  }

  Widget _list(List<ExerciseItem> all) {
    final text = Theme.of(context).textTheme;
    final query = _query.trim();
    final shown = all
        .where((e) => _bodyPart == null || e.bodyPart == _bodyPart)
        .where((e) => query.isEmpty || e.nameKo.contains(query))
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        TextField(
          key: const Key('exercise-search'),
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: '종목 이름',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 14),
        ChoiceChips<String?>(
          options: [
            (null, '전체'),
            for (final entry in bodyPartLabels.entries)
              (entry.key, entry.value),
          ],
          selected: {_bodyPart},
          onTap: (v) => setState(() => _bodyPart = v),
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              '찾는 종목이 없어요',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
          ),
        for (final e in shown)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: ExerciseThumb(code: e.code),
            title: Text(e.nameKo, style: text.titleMedium),
            subtitle: Text(
              exerciseSubtitle(e.bodyPart, e.loadType),
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            trailing: const Icon(Icons.add_rounded, color: AppColors.lime),
            onTap: () => context.pop(e),
          ),
      ],
    );
  }

  Widget _failed() {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          const Icon(
            Icons.wifi_off_rounded,
            size: 48,
            color: AppColors.textSecondary,
          ),
          const SizedBox(height: 20),
          Text('종목을 불러오지 못했어요', style: text.headlineSmall),
          const SizedBox(height: 12),
          Text(
            '연결을 확인하고 다시 시도해 주세요.',
            style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
          ),
          const Spacer(flex: 2),
          PrimaryButton(
            label: '다시 시도',
            onPressed: () => ref.invalidate(exerciseListProvider),
          ),
        ],
      ),
    );
  }
}
