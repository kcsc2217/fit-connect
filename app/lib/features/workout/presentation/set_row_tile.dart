import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_session_state.dart';

/// 세트 줄 (프로토타입 `.set`): 번호 · 무게 칸 · 횟수 칸 · 완료 체크.
/// 칸을 고치면 바로 [onWeight]·[onReps]로 알린다 (형식이 맞으면 컨트롤러가 저장).
class SetRowTile extends StatefulWidget {
  const SetRowTile({
    required this.index,
    required this.row,
    required this.onWeight,
    required this.onReps,
    required this.onToggle,
    super.key,
  });

  final int index;
  final SetRow row;
  final ValueChanged<String> onWeight;
  final ValueChanged<String> onReps;
  final VoidCallback onToggle;

  @override
  State<SetRowTile> createState() => _SetRowTileState();
}

class _SetRowTileState extends State<SetRowTile> {
  late final _weight = TextEditingController(text: widget.row.weightText);
  late final _reps = TextEditingController(text: widget.row.repsText);
  final _weightFocus = FocusNode();
  final _repsFocus = FocusNode();

  @override
  void didUpdateWidget(SetRowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 밖에서 값이 바뀌었을 때만 칸을 맞춘다 (입력 중인 칸은 건드리지 않는다)
    _sync(_weight, _weightFocus, widget.row.weightText);
    _sync(_reps, _repsFocus, widget.row.repsText);
  }

  static void _sync(TextEditingController c, FocusNode f, String value) {
    if (!f.hasFocus && c.text != value) c.text = value;
  }

  @override
  void dispose() {
    _weight.dispose();
    _reps.dispose();
    _weightFocus.dispose();
    _repsFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final row = widget.row;
    final i = widget.index;
    final done = row.completed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
          decoration: BoxDecoration(
            color: done
                ? AppColors.lime.withValues(alpha: 0.12)
                : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: done ? AppColors.lime : AppColors.border),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: Text(
                  '${i + 1}',
                  style: text.titleMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              // 칸 이름표는 줄 번호가 아니라 줄 이름표 기준: 위 줄을 지워 번호가 당겨져도 입력 중인 칸이 새로 만들어지지 않게 (013 리뷰 4)
              Expanded(
                child: _NumberField(
                  fieldKey: ValueKey('weight-${row.key}'),
                  controller: _weight,
                  focusNode: _weightFocus,
                  unit: 'kg',
                  decimal: true,
                  onChanged: widget.onWeight,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _NumberField(
                  fieldKey: ValueKey('reps-${row.key}'),
                  controller: _reps,
                  focusNode: _repsFocus,
                  unit: '회',
                  decimal: false,
                  onChanged: widget.onReps,
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                checked: done,
                label: '${i + 1}세트 완료',
                child: InkWell(
                  key: Key('check-$i'),
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    widget.onToggle();
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: done ? AppColors.lime : AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: done
                        ? const Icon(
                            Icons.check_rounded,
                            color: AppColors.onLime,
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (row.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 0, 0),
            child: Text(
              row.error!,
              style: text.bodySmall?.copyWith(color: AppColors.error),
            ),
          ),
      ],
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.fieldKey,
    required this.controller,
    required this.focusNode,
    required this.unit,
    required this.decimal,
    required this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String unit;
  final bool decimal;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textAlign: TextAlign.end,
      inputFormatters: [
        // 소수점이 쉼표인 지역의 키패드는 ','를 낸다
        if (decimal) _commaToDot,
        FilteringTextInputFormatter.allow(
          RegExp(decimal ? r'[0-9.]' : r'[0-9]'),
        ),
        LengthLimitingTextInputFormatter(decimal ? 6 : 3),
      ],
      style: text.titleLarge,
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: '-',
        // suffixText·suffix는 칸이 비어 있고 포커스가 없으면 숨는다. 단위는 항상 보이게 suffixIcon으로 둔다
        suffixIcon: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            unit,
            style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        suffixIconConstraints: const BoxConstraints(),
      ),
    );
  }
}

final _commaToDot = TextInputFormatter.withFunction(
  (oldValue, newValue) =>
      newValue.copyWith(text: newValue.text.replaceAll(',', '.')),
);
