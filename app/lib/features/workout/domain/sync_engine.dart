import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/core/network/api_exception.dart';
import 'package:trainer_ssaem/core/time/delay.dart';
import 'package:trainer_ssaem/features/auth/data/current_user.dart';
import 'package:trainer_ssaem/features/workout/data/workout_api.dart';
import 'package:trainer_ssaem/features/workout/data/workout_store.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';

/// 전송 대기 기록을 서버로 보낸다 (계획 012, 명세 "앱: 동기화").
///
/// - 기록 직후·앱이 앞으로 올 때 [schedule]한다. 짧게(2초) 모아서 보낸다.
/// - 한 번에 하나만 보낸다 (single-flight). 보내는 중에 또 예약되면 끝난 뒤 한 번 더 돈다.
/// - 대기 기록이 없어질 때까지 100건씩 보낸다. 연결·서버 오류면 2→4→8→…→60초 간격으로 다시 시도한다.
/// - 세션이 만료되면 멈춘다 (로그인 화면으로 보내는 것은 인터셉터). 다시 로그인하면 다음 예약부터 보낸다.
class SyncEngine {
  SyncEngine({
    required this._store,
    required this._api,
    required this._currentUserId,
    required this._delay,
  });

  static const debounce = Duration(seconds: 2);
  static const batchSize = 100;
  static const maxBackoff = Duration(seconds: 60);

  final WorkoutStore _store;
  final WorkoutApi _api;
  final Future<int?> Function() _currentUserId;
  final Future<void> Function(Duration) _delay;

  Future<void>? _running;
  bool _again = false;
  int _failures = 0;

  /// 연결 실패·서버 오류로 다시 시도하는 중인지 (화면의 연결 끊김 안내)
  bool get offline => _offline;
  bool _offline = false;
  // sync: 상태가 바뀐 그 순간 알린다 (전송이 끝난 직후 화면이 옛 상태를 보지 않게)
  final _offlineChanges = StreamController<bool>.broadcast(sync: true);

  /// [offline]이 바뀔 때 알린다
  Stream<bool> get offlineChanges => _offlineChanges.stream;

  void _setOffline(bool value) {
    if (_offline == value) return;
    _offline = value;
    _offlineChanges.add(value);
  }

  /// 전송을 예약한다. 이미 보내는 중이면 끝난 뒤 한 번 더 돈다
  void schedule() {
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _loop().whenComplete(() {
      _running = null;
      // 마지막 확인과 끝 사이에 들어온 예약을 놓치지 않는다
      if (_again) schedule();
    });
  }

  /// 지금 진행 중인 전송이 (다시 시도까지 포함해) 끝날 때까지 기다린다
  Future<void> get idle async {
    while (_running != null) {
      await _running;
    }
  }

  Future<void> _loop() async {
    try {
      await _delay(debounce);
      do {
        _again = false;
        final userId = await _currentUserId();
        if (userId == null) return; // 로그인 안 됨 (또는 세션 만료로 토큰이 지워짐)
        // 다른 회원의 기기 기록이면 지운다 (앞 회원 기록이 이 회원 토큰으로 올라가지 않게)
        await _store.claimOwner(userId);
        switch (await _sendAll()) {
          case _Pass.done:
            _failures = 0;
            _setOffline(false);
          case _Pass.stop:
            _failures = 0;
            _setOffline(false);
            return;
          case _Pass.retry:
            _failures++;
            _setOffline(true);
            await _delay(backoff(_failures));
            _again = true;
        }
      } while (_again);
    } on Object catch (e, st) {
      // 예상하지 못한 오류(기기 DB 등). 기록은 대기로 남아 다음 예약 때 다시 보낸다
      debugPrint('운동 기록 전송 실패: $e\n$st');
    }
  }

  /// 대기 기록이 없어질 때까지 묶음으로 보낸다
  Future<_Pass> _sendAll() async {
    // 이번 전송에서 이미 보낸 항목. 응답 뒤에도 대기로 남은 항목(보내는 중 수정, 세션 없음)을 또 보내며 맴돌지 않게
    final sent = <String>{};
    while (true) {
      final taken = await _store.takePending(limit: batchSize, exclude: sent);
      if (taken.isEmpty) return _Pass.done;
      sent
        ..addAll(taken.sessions.map((s) => s.clientId))
        ..addAll(taken.sets.map((s) => s.clientId));

      // 숫자로 바꿀 수 없는 세트는 그 항목만 실패로 표시한다.
      // 그러지 않으면 요청 본문을 만들다 실패해 이 묶음과 그 뒤 기록이 영원히 못 간다 (리뷰 1)
      final invalid = taken.sets.where((s) => !_sendable(s)).toList();
      if (invalid.isNotEmpty) {
        debugPrint('운동 기록 세트 ${invalid.length}건: 숫자 형식 오류로 보내지 않음');
        await _store.markFailed(
          PendingBatch(sessions: const [], sets: invalid),
          'INVALID_VALUE',
        );
      }
      final batch = PendingBatch(
        sessions: taken.sessions,
        sets: taken.sets.where(_sendable).toList(),
      );
      if (batch.isEmpty) continue;

      final List<SyncItemResult> results;
      try {
        results = await _api.sync(syncRequestBody(batch));
      } on SessionExpiredException {
        return _Pass.stop;
      } on ApiException catch (e) {
        if (e.status == 400) {
          // 묶음 형식을 서버가 거절함. 같은 묶음을 영원히 다시 보내지 않게 실패로 표시한다
          debugPrint('운동 기록 묶음 거절: ${e.code} (${batch.length}건)');
          await _store.markFailed(batch, e.code);
          continue;
        }
        if (e.status >= 500) return _Pass.retry; // SYNC_BUSY(503) 등
        // 403(기록할 수 없는 회원)·404 등: 다시 보내도 같다. 기록은 대기로 두고 멈춘다 (리뷰 2)
        debugPrint('운동 기록 전송 멈춤: ${e.status} ${e.code}');
        return _Pass.stop;
      } on UnknownApiException catch (e) {
        final status = e.status;
        if (status == null || status >= 500) return _Pass.retry;
        debugPrint('운동 기록 전송 멈춤: $status');
        return _Pass.stop;
      } on NetworkException {
        return _Pass.retry; // 연결 끊김, 타임아웃
      }
      await _store.applyResults(batch, results);
    }
  }

  /// 요청 본문(JSON 숫자)으로 바꿀 수 있는 세트인지
  static bool _sendable(LocalSet s) =>
      _finite(s.weightKg) && (s.rpe == null || _finite(s.rpe!));

  static bool _finite(String value) => num.tryParse(value)?.isFinite ?? false;

  /// 연속 실패 n번째의 재시도 간격: 2, 4, 8, 16, 32, 60, 60, … 초
  static Duration backoff(int failures) {
    final seconds = 2 << (failures - 1).clamp(0, 5);
    return seconds >= maxBackoff.inSeconds
        ? maxBackoff
        : Duration(seconds: seconds);
  }
}

enum _Pass {
  /// 보낼 것이 없음
  done,

  /// 세션 만료, 403·404처럼 다시 보내도 같은 거절. 다시 시도하지 않는다
  stop,

  /// 연결·서버 오류. 간격을 두고 다시 시도한다
  retry,
}

final syncEngineProvider = Provider<SyncEngine>(
  (ref) => SyncEngine(
    store: ref.watch(workoutStoreProvider),
    api: ref.watch(workoutApiProvider),
    currentUserId: ref.watch(currentUserIdProvider),
    delay: ref.watch(syncDelayProvider),
  ),
);

/// 전송이 연결 실패로 밀려 있는지
final syncOfflineProvider = StreamProvider<bool>((ref) async* {
  final engine = ref.watch(syncEngineProvider);
  yield engine.offline;
  yield* engine.offlineChanges;
});
