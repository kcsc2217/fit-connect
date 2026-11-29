import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trainer_ssaem/features/auth/data/token_storage.dart';

/// 지금 로그인한 회원 id. access 토큰(JWT)의 sub에서 읽는다 (서버 JwtProvider가 sub에 회원 id를 넣는다).
/// 로그인 안 됐거나 읽을 수 없으면 null. 서명은 확인하지 않는다 (확인은 서버가 한다).
final currentUserIdProvider = Provider<Future<int?> Function()>((ref) {
  final storage = ref.watch(tokenStorageProvider);
  return () async {
    final access = await storage.readAccessToken();
    return access == null ? null : jwtSubject(access);
  };
});

/// JWT 본문의 sub를 정수로. 형식이 다르면 null
int? jwtSubject(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final sub = payload is Map<String, dynamic> ? payload['sub'] : null;
    return sub is String ? int.tryParse(sub) : null;
  } on FormatException {
    return null;
  }
}
