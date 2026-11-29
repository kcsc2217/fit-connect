import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import 'package:trainer_ssaem/core/time/clock.dart';
import 'package:trainer_ssaem/features/workout/data/workout_database.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_models.dart';
import 'package:trainer_ssaem/features/workout/domain/workout_recorder.dart';

/// 기기 운동 기록 저장소 (SQL). 기록·전송·종목 사전이 모두 이곳을 거친다.
/// 시각은 UTC 마이크로초 정수로 저장한다 (서버 DATETIME(6)과 같은 정밀도).
class WorkoutStore {
  WorkoutStore(this._open);

  final Future<Database> Function() _open;
  late final Future<Database> _db = _open();
  final _changes = StreamController<void>.broadcast();

  static const _owner = 'owner_user_id';

  /// 기록·전송 상태가 바뀔 때마다 알린다 (전송 대기 수를 다시 세는 데 쓴다)
  Stream<void> get changes => _changes.stream;

  void _changed() => _changes.add(null);

  // ---- 세션·세트 쓰기 ----

  /// 세션을 새로 넣거나 덮어쓴다 (client_id 기준)
  Future<void> saveSession(LocalSession session) async {
    await _upsert('sessions', session.clientId, _sessionRow(session));
    _changed();
  }

  /// 세트를 새로 넣거나 덮어쓴다 (client_id 기준)
  Future<void> saveSet(LocalSet set) async {
    await _upsert('sets', set.clientId, _setRow(set));
    _changed();
  }

  // INSERT OR REPLACE는 행을 지웠다 다시 넣어 세트가 가리키는 세션에서 FK 위반이 나므로 UPDATE → 없으면 INSERT
  Future<void> _upsert(
    String table,
    String clientId,
    Map<String, Object?> row,
  ) async {
    final db = await _db;
    await db.transaction((txn) async {
      final updated = await txn.update(
        table,
        row,
        where: 'client_id = ?',
        whereArgs: [clientId],
      );
      if (updated == 0) await txn.insert(table, row);
    });
  }

  // ---- 조회 ----

  Future<LocalSession?> findSession(String clientId) async {
    final rows = await (await _db).query(
      'sessions',
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
    return rows.isEmpty ? null : _session(rows.single);
  }

  Future<LocalSet?> findSet(String clientId) async {
    final rows = await (await _db).query(
      'sets',
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
    return rows.isEmpty ? null : _set(rows.single);
  }

  /// 세션의 세트 (지운 세트 포함), 종목 순서·세트 순서대로
  Future<List<LocalSet>> setsOfSession(String sessionClientId) async {
    final rows = await (await _db).query(
      'sets',
      where: 'session_client_id = ?',
      whereArgs: [sessionClientId],
      orderBy: 'exercise_order, set_order',
    );
    return rows.map(_set).toList();
  }

  /// 같은 세션에서 그 종목의 마지막 세트 (지운 세트 제외)
  Future<LocalSet?> lastSetInSession(
    String sessionClientId,
    int exerciseId,
  ) async {
    final rows = await (await _db).query(
      'sets',
      where: 'session_client_id = ? AND exercise_id = ? AND deleted = 0',
      whereArgs: [sessionClientId, exerciseId],
      orderBy: 'set_order DESC, performed_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _set(rows.single);
  }

  /// 그 종목의 가장 최근 기록 (지운 세트와 지운 세션의 세트 제외, 011 리뷰 결정과 같은 규칙)
  Future<LocalSet?> lastSetOfExercise(
    int exerciseId, {
    String? excludeSessionClientId,
  }) async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT st.* FROM sets st
      JOIN sessions se ON se.client_id = st.session_client_id
      WHERE st.exercise_id = ? AND st.deleted = 0 AND se.deleted = 0
        AND st.session_client_id <> ?
      ORDER BY st.performed_at DESC
      LIMIT 1''',
      [exerciseId, excludeSessionClientId ?? ''],
    );
    return rows.isEmpty ? null : _set(rows.single);
  }

  /// 끝나지 않은 가장 최근 세션 (지운 세션 제외). 기록 화면 이어서 열기
  /// [activeSince]가 있으면 마지막 기록이 그 시각 이후인 세션만 (오래 방치된 세션은 이어서 열지 않음)
  Future<LocalSession?> activeSession({DateTime? activeSince}) async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT s.* FROM sessions s
      WHERE s.ended_at IS NULL AND s.deleted = 0 AND $_lastActivity >= ?
      ORDER BY s.started_at DESC
      LIMIT 1''',
      [activeSince == null ? 0 : _micros(activeSince)],
    );
    return rows.isEmpty ? null : _session(rows.single);
  }

  /// 끝나지 않았는데 마지막 기록이 [before]보다 오래된 세션과 그 마지막 기록 시각 (013 리뷰 7)
  Future<List<(LocalSession, DateTime)>> staleOpenSessions(
    DateTime before,
  ) async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT s.*, $_lastActivity AS last_activity FROM sessions s
      WHERE s.ended_at IS NULL AND s.deleted = 0 AND $_lastActivity < ?''',
      [_micros(before)],
    );
    return [for (final r in rows) (_session(r), _time(r['last_activity']))];
  }

  /// 세션의 마지막 기록 시각: 세션과 그 세트 중 가장 늦은 수정 시각
  static const _lastActivity = '''
      MAX(s.client_updated_at, COALESCE(
        (SELECT MAX(st.client_updated_at) FROM sets st WHERE st.session_client_id = s.client_id),
        0))''';

  // ---- 전송 ----

  /// 보낼 묶음. 세션을 먼저 담고 남는 자리에 세트를 담는다 (명세: 세션은 그 세트보다 먼저).
  /// [exclude]: 이번 전송에서 이미 보낸 항목 (응답 뒤에도 대기로 남은 항목을 같은 전송에서 또 보내지 않게)
  Future<PendingBatch> takePending({
    required int limit,
    Set<String> exclude = const {},
  }) async {
    final db = await _db;
    final sessions = (await db.query(
      'sessions',
      where: 'sync_state = ?',
      whereArgs: [SyncState.pending.wire],
      orderBy: 'started_at, client_id',
      limit: limit + exclude.length,
    )).map(_session).where((s) => !exclude.contains(s.clientId)).take(limit);
    final sessionList = sessions.toList();
    final room = limit - sessionList.length;
    final sets = room <= 0
        ? <LocalSet>[]
        : (await db.query(
                'sets',
                where: 'sync_state = ?',
                whereArgs: [SyncState.pending.wire],
                orderBy: 'performed_at, client_id',
                limit: room + exclude.length,
              ))
              .map(_set)
              .where((s) => !exclude.contains(s.clientId))
              .take(room)
              .toList();
    return PendingBatch(sessions: sessionList, sets: sets);
  }

  /// 서버 결과를 반영한다. 보낼 때의 수정 시각이 그대로인 항목만 바꾼다:
  /// 보내는 동안 사용자가 고쳤으면 0행이 바뀌고 대기로 남아 다음에 새 값이 간다.
  /// - APPLIED·IGNORED → 전송 완료
  /// - FAILED(SESSION_NOT_FOUND) → 대기 유지 (세션이 먼저 가면 성공). 단 기기 세션이 실패로 표시돼 있으면 세트도 실패
  /// - 그 밖의 FAILED → 실패 (다시 보내지 않음)
  /// - 결과가 없는 항목 → 대기 유지
  Future<void> applyResults(
    PendingBatch batch,
    List<SyncItemResult> results,
  ) async {
    final byKey = {
      for (final r in results) '${r.type.wire}:${r.clientId.toLowerCase()}': r,
    };
    SyncItemResult? resultOf(SyncItemType type, String clientId) =>
        byKey['${type.wire}:${clientId.toLowerCase()}'];

    final db = await _db;
    await db.transaction((txn) async {
      for (final s in batch.sessions) {
        final r = resultOf(SyncItemType.session, s.clientId);
        final next = r == null ? null : _nextState(r);
        if (next != null) {
          await _mark(
            txn,
            'sessions',
            s.clientId,
            s.clientUpdatedAt,
            next,
            r!.reason,
          );
        }
      }
      for (final s in batch.sets) {
        final r = resultOf(SyncItemType.set, s.clientId);
        var next = r == null ? null : _nextState(r);
        if (r?.reason == 'SESSION_NOT_FOUND' &&
            await _sessionFailed(txn, s.sessionClientId)) {
          next = SyncState.failed;
        }
        if (next != null) {
          await _mark(
            txn,
            'sets',
            s.clientId,
            s.clientUpdatedAt,
            next,
            r!.reason,
          );
        }
      }
    });
    _changed();
  }

  /// 묶음 전체를 실패로 (서버가 묶음 형식을 거절함)
  Future<void> markFailed(PendingBatch batch, String reason) async {
    final db = await _db;
    await db.transaction((txn) async {
      for (final s in batch.sessions) {
        await _mark(
          txn,
          'sessions',
          s.clientId,
          s.clientUpdatedAt,
          SyncState.failed,
          reason,
        );
      }
      for (final s in batch.sets) {
        await _mark(
          txn,
          'sets',
          s.clientId,
          s.clientUpdatedAt,
          SyncState.failed,
          reason,
        );
      }
    });
    _changed();
  }

  static SyncState? _nextState(SyncItemResult r) => switch (r.outcome) {
    'APPLIED' || 'IGNORED' => SyncState.synced,
    'FAILED' when r.reason == 'SESSION_NOT_FOUND' => null,
    'FAILED' => SyncState.failed,
    _ => null, // 모르는 결과는 대기로 둔다
  };

  Future<bool> _sessionFailed(Transaction txn, String sessionClientId) async {
    final rows = await txn.query(
      'sessions',
      columns: ['sync_state'],
      where: 'client_id = ?',
      whereArgs: [sessionClientId],
    );
    return rows.isNotEmpty &&
        rows.single['sync_state'] == SyncState.failed.wire;
  }

  Future<void> _mark(
    Transaction txn,
    String table,
    String clientId,
    DateTime sentUpdatedAt,
    SyncState state,
    String? reason,
  ) => txn.update(
    table,
    {
      'sync_state': state.wire,
      'fail_reason': state == SyncState.failed ? reason : null,
    },
    where: 'client_id = ? AND client_updated_at = ?',
    whereArgs: [clientId, _micros(sentUpdatedAt)],
  );

  /// 전송 대기 수 (세션 + 세트)
  Future<int> pendingCount() async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT (SELECT COUNT(*) FROM sessions WHERE sync_state = ?)
           + (SELECT COUNT(*) FROM sets WHERE sync_state = ?) AS n''',
      [SyncState.pending.wire, SyncState.pending.wire],
    );
    return rows.single['n']! as int;
  }

  // ---- 종목 사전 ----

  /// 기기 종목 사전을 통째로 바꾼다
  Future<void> replaceExercises(List<ExerciseItem> items) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('exercises');
      final batch = txn.batch();
      for (final e in items) {
        batch.insert('exercises', {
          'id': e.id,
          'code': e.code,
          'name_ko': e.nameKo,
          'body_part': e.bodyPart,
          'load_type': e.loadType,
          'default_rest_sec': e.defaultRestSec,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<ExerciseItem>> exercises() async {
    final rows = await (await _db).query('exercises', orderBy: 'id');
    return rows
        .map(
          (r) => ExerciseItem(
            id: r['id']! as int,
            code: r['code']! as String,
            nameKo: r['name_ko']! as String,
            bodyPart: r['body_part']! as String,
            loadType: r['load_type']! as String,
            defaultRestSec: r['default_rest_sec']! as int,
          ),
        )
        .toList();
  }

  // ---- 기기 기록의 주인 ----

  Future<int?> ownerUserId() async {
    final rows = await (await _db).query(
      'meta',
      where: 'key = ?',
      whereArgs: [_owner],
    );
    return rows.isEmpty ? null : int.tryParse(rows.single['value']! as String);
  }

  /// 기기 기록의 주인을 [userId]로 정한다. 주인이 다른 회원이면 그 회원의 기록(세션·세트)을 지운다:
  /// 지우지 않으면 앞 회원의 전송 대기 기록이 새 회원의 토큰으로 올라간다. 종목 사전은 공통이라 둔다.
  /// 지웠으면 true
  Future<bool> claimOwner(int userId) async {
    final db = await _db;
    final wiped = await db.transaction((txn) async {
      final rows = await txn.query(
        'meta',
        where: 'key = ?',
        whereArgs: [_owner],
      );
      final current = rows.isEmpty ? null : rows.single['value'];
      if (current == '$userId') return false;
      final wipe = current != null;
      if (wipe) {
        await txn.delete('sets');
        await txn.delete('sessions');
      }
      await txn.insert('meta', {
        'key': _owner,
        'value': '$userId',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return wipe;
    });
    if (wiped) _changed();
    return wiped;
  }

  // ---- 행 변환 ----

  static int _micros(DateTime t) => t.toUtc().microsecondsSinceEpoch;

  static DateTime _time(Object? micros) =>
      DateTime.fromMicrosecondsSinceEpoch(micros! as int, isUtc: true);

  static Map<String, Object?> _sessionRow(LocalSession s) => {
    'client_id': s.clientId,
    'started_at': _micros(s.startedAt),
    'ended_at': s.endedAt == null ? null : _micros(s.endedAt!),
    'condition_note': s.conditionNote,
    'deleted': s.deleted ? 1 : 0,
    'client_updated_at': _micros(s.clientUpdatedAt),
    'sync_state': s.syncState.wire,
    'fail_reason': s.failReason,
  };

  static LocalSession _session(Map<String, Object?> r) => LocalSession(
    clientId: r['client_id']! as String,
    startedAt: _time(r['started_at']),
    endedAt: r['ended_at'] == null ? null : _time(r['ended_at']),
    conditionNote: r['condition_note'] as String?,
    deleted: r['deleted'] == 1,
    clientUpdatedAt: _time(r['client_updated_at']),
    syncState: SyncState.fromWire(r['sync_state']! as String),
    failReason: r['fail_reason'] as String?,
  );

  static Map<String, Object?> _setRow(LocalSet s) => {
    'client_id': s.clientId,
    'session_client_id': s.sessionClientId,
    'exercise_id': s.exerciseId,
    'exercise_order': s.exerciseOrder,
    'set_order': s.setOrder,
    'weight_kg': s.weightKg,
    'reps': s.reps,
    'rpe': s.rpe,
    'completed': s.completed ? 1 : 0,
    'deleted': s.deleted ? 1 : 0,
    'performed_at': _micros(s.performedAt),
    'client_updated_at': _micros(s.clientUpdatedAt),
    'sync_state': s.syncState.wire,
    'fail_reason': s.failReason,
  };

  static LocalSet _set(Map<String, Object?> r) => LocalSet(
    clientId: r['client_id']! as String,
    sessionClientId: r['session_client_id']! as String,
    exerciseId: r['exercise_id']! as int,
    exerciseOrder: r['exercise_order']! as int,
    setOrder: r['set_order']! as int,
    weightKg: r['weight_kg']! as String,
    reps: r['reps']! as int,
    rpe: r['rpe'] as String?,
    completed: r['completed'] == 1,
    deleted: r['deleted'] == 1,
    performedAt: _time(r['performed_at']),
    clientUpdatedAt: _time(r['client_updated_at']),
    syncState: SyncState.fromWire(r['sync_state']! as String),
    failReason: r['fail_reason'] as String?,
  );
}

final workoutStoreProvider = Provider<WorkoutStore>(
  (ref) => WorkoutStore(() => ref.read(workoutDatabaseProvider)),
);

/// 끝나지 않은 운동 (오늘 탭의 "이어서 기록하기"). 기록이 바뀔 때마다 다시 찾는다
/// 마지막 기록이 [WorkoutRecorder.staleAfter]보다 오래된 세션은 이어서 열지 않는다 (기록 화면을 열 때 자동으로 마침)
final activeSessionProvider = StreamProvider.autoDispose<LocalSession?>((ref) {
  final store = ref.watch(workoutStoreProvider);
  final clock = ref.watch(clockProvider);
  return _recount(
    ref,
    store,
    () => store.activeSession(
      activeSince: clock().toUtc().subtract(WorkoutRecorder.staleAfter),
    ),
  );
});

/// 전송 대기 수 (세션 + 세트). 기록·전송 결과가 바뀔 때마다 다시 센다
final pendingCountProvider = StreamProvider<int>((ref) {
  final store = ref.watch(workoutStoreProvider);
  return _recount(ref, store, store.pendingCount);
});

/// 저장소가 바뀔 때마다 [read]를 다시 읽는 스트림.
/// 변경 알림을 먼저 구독한 뒤 처음 값을 읽는다: 읽는 사이에 온 알림을 놓치지 않게 (012 리뷰 4).
/// sqflite는 쿼리를 들어온 순서대로 처리하므로 값도 순서대로 나온다
Stream<T> _recount<T>(Ref ref, WorkoutStore store, Future<T> Function() read) {
  final values = StreamController<T>();
  Future<void> emit() async {
    final value = await read();
    if (!values.isClosed) values.add(value);
  }

  final subscription = store.changes.listen((_) => emit());
  emit();
  ref.onDispose(() {
    subscription.cancel();
    values.close();
  });
  return values.stream;
}
