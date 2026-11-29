import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/core/theme/app_colors.dart';

/// 종목 사진 에셋 경로. 파일 이름은 종목 code (scripts/fetch_exercise_images.py가 만든다)
String exerciseImageAsset(String code) => 'assets/exercises/$code.jpg';

/// 종목 썸네일 (정사각형, 모서리 둥글게). 사진이 없는 종목(사용자 종목 등)은 운동 아이콘을 보여 준다
class ExerciseThumb extends StatelessWidget {
  const ExerciseThumb({super.key, required this.code, this.size = 48});

  final String code;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size / 4),
    child: SizedBox.square(
      dimension: size,
      child: Image.asset(
        exerciseImageAsset(code),
        fit: BoxFit.cover,
        // 썸네일 크기만큼만 풀어 메모리를 아낀다
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) => ColoredBox(
          color: AppColors.surfaceHigh,
          child: Icon(
            Icons.fitness_center_rounded,
            size: size / 2,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    ),
  );
}
