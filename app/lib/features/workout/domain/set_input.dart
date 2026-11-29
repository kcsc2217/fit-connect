/// 세트 입력값 검사. 서버 검증(SyncItemValidator)과 같은 범위이고, 화면과 기록기가 같이 쓴다 (규칙이 갈리지 않게).
/// 맞으면 null, 틀리면 화면에 보일 문구.
library;

final _weight = RegExp(r'^\d{1,3}(\.\d{1,2})?$');
final _reps = RegExp(r'^\d{1,3}$');
final _rpe = RegExp(r'^([1-9](\.[05])?|10(\.0)?)$');

/// 무게 0~999.99kg, 소수 둘째 자리까지
String? weightError(String text) =>
    _weight.hasMatch(text) ? null : '무게는 0~999.99kg으로 넣어 주세요';

/// 횟수 1~999
String? repsError(String text) =>
    _reps.hasMatch(text) && int.parse(text) >= 1 ? null : '횟수는 1~999회로 넣어 주세요';

/// RPE 1~10, 0.5 단위
String? rpeError(String text) =>
    _rpe.hasMatch(text) ? null : 'RPE는 1~10, 0.5 단위로 넣어 주세요';
