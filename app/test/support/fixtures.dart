import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:trainer_ssaem/features/auth/domain/auth_models.dart';

import 'fake_http_adapter.dart';

/// 테스트용 토큰 묶음
AuthTokens tokens(String access, String refresh) => AuthTokens(
  accessToken: access,
  accessTokenExpiresAt: DateTime.utc(2026, 11, 12, 12, 30),
  refreshToken: refresh,
  refreshTokenExpiresAt: DateTime.utc(2026, 11, 26, 12),
);

/// 서버 토큰 응답 본문 (갱신)
Map<String, Object?> tokenJson(String access, String refresh) => {
  'accessToken': access,
  'accessTokenExpiresAt': '2026-11-12T12:30:00Z',
  'refreshToken': refresh,
  'refreshTokenExpiresAt': '2026-11-26T12:00:00Z',
};

/// 서버 로그인 응답 본문
Map<String, Object?> loginJson(
  String access,
  String refresh, {
  String status = 'ACTIVE',
}) => {...tokenJson(access, refresh), 'status': status};

/// 서버 내 정보 응답 본문
Map<String, Object?> meJson({
  String nickname = '회원1234',
  String status = 'ACTIVE',
  String createdAt = '2026-11-05T03:00:00Z',
  List<String> providers = const ['KAKAO'],
}) => {
  'id': 1,
  'nickname': nickname,
  'status': status,
  'createdAt': createdAt,
  'providers': providers,
};

const mePath = '/api/v1/users/me';
const loginPath = '/api/v1/auth/login';
const refreshPath = '/api/v1/auth/refresh';
const logoutPath = '/api/v1/auth/logout';
const profilePath = '/api/v1/users/me/profile';

/// 서버가 발급하는 것과 같은 모양의 access (sub = 회원 id). 서명은 앱이 확인하지 않는다
String jwt(int userId) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': '$userId', 'exp': 1900000000})}.sig';
}

const syncPath = '/api/v1/workouts/sync';
const exercisesPath = '/api/v1/exercises';

/// 동기화 요청 본문
Map<String, dynamic> syncBodyOf(RequestOptions request) =>
    request.data is String
    ? jsonDecode(request.data as String) as Map<String, dynamic>
    : request.data as Map<String, dynamic>;

/// 요청의 모든 항목에 같은 결과를 돌려주는 동기화 응답. [overrides]로 항목별 결과를 바꾼다
FakeResponse syncResults(
  RequestOptions request, {
  String outcome = 'APPLIED',
  Map<String, (String, String?)> overrides = const {},
}) {
  final body = syncBodyOf(request);
  Map<String, Object?> result(Object? item, String type) {
    final id = (item! as Map<String, dynamic>)['clientId'] as String;
    final (o, reason) = overrides[id] ?? (outcome, null);
    return {'clientId': id, 'type': type, 'outcome': o, 'reason': reason};
  }

  return FakeResponse(200, {
    'results': [
      for (final s in body['sessions'] as List<dynamic>) result(s, 'SESSION'),
      for (final s in body['sets'] as List<dynamic>) result(s, 'SET'),
    ],
  });
}

/// 서버 종목 사전 응답 한 항목
Map<String, Object?> exerciseJson(int id, String nameKo) => {
  'id': id,
  'code': 'EX_$id',
  'nameKo': nameKo,
  'bodyPart': 'CHEST',
  'loadType': 'BARBELL',
  'defaultRestSec': 90,
};
