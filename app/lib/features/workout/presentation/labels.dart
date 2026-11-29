/// 운동 종목 화면 이름 (서버 enum 값 → 한글)
library;

const bodyPartLabels = {
  'CHEST': '가슴',
  'BACK': '등',
  'SHOULDER': '어깨',
  'LEGS': '하체',
  'ARMS': '팔',
  'CORE': '코어',
};

const loadTypeLabels = {
  'BARBELL': '바벨',
  'DUMBBELL': '덤벨',
  'MACHINE': '머신',
  'BODYWEIGHT': '맨몸',
};

/// "가슴 · 바벨"
String exerciseSubtitle(String bodyPart, String loadType) =>
    [bodyPartLabels[bodyPart], loadTypeLabels[loadType]].nonNulls.join(' · ');

/// 초를 "1:30"으로
String mmss(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
