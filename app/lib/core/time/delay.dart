import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 기다리기. 전송 엔진의 디바운스·재시도 간격에 쓴다.
/// 테스트에서 실제로 기다리지 않고 기다린 시간만 기록하려고 provider로 둔다 (clockProvider와 같은 이유).
final syncDelayProvider = Provider<Future<void> Function(Duration)>(
  (ref) => Future<void>.delayed,
);
