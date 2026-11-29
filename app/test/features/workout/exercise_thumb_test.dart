import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trainer_ssaem/features/workout/presentation/exercise_thumb.dart';

/// 썸네일을 띄우고 사진 읽기(실제 파일 입출력)가 끝날 때까지 기다린다
Future<void> pumpThumb(WidgetTester tester, String code) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: ExerciseThumb(code: code)),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump();
}

void main() {
  testWidgets('종목 사진이 있으면 그 종목 code의 사진을 보여 준다', (tester) async {
    // given
    const code = 'BACK_SQUAT';

    // when
    await pumpThumb(tester, code);

    // then
    final shown = tester
        .widgetList<Image>(find.byType(Image))
        .map((i) => i.image)
        // 썸네일 크기로 줄여 읽으면 ResizeImage로 감싸진다
        .map((p) => p is ResizeImage ? p.imageProvider : p)
        .whereType<AssetImage>()
        .map((a) => a.assetName)
        .join(',');
    expect(
      (shown, find.byIcon(Icons.fitness_center_rounded).evaluate().length),
      (exerciseImageAsset(code), 0),
    );
  });

  testWidgets('종목 사진이 없으면 운동 아이콘을 보여 준다', (tester) async {
    // given: 사진이 없는 종목 (사용자가 추가한 종목 등)
    const code = 'MY_GYM_ONLY';

    // when
    await pumpThumb(tester, code);

    // then
    expect(find.byIcon(Icons.fitness_center_rounded), findsOneWidget);
  });

  test('종목 사전 CSV의 모든 종목 사진이 앱에 들어 있다', () async {
    // given
    TestWidgetsFlutterBinding.ensureInitialized();
    final codes = File('../docs/data/exercises.csv')
        .readAsLinesSync()
        .skip(1)
        .where((line) => line.trim().isNotEmpty)
        .map((line) => line.split(',').first)
        .toList();

    // when
    final missing = <String>[];
    for (final code in codes) {
      try {
        await rootBundle.load(exerciseImageAsset(code));
      } on Object {
        missing.add(code);
      }
    }

    // then
    expect((codes.isNotEmpty, missing.join(',')), (true, ''));
  });
}
