package com.fitness.common.exception

/**
 * 우리 코드가 의도해서 던지는 예외. 기능별 예외는 이 클래스를 상속하거나 ErrorCode만 바꿔 던진다.
 * [properties]는 응답 ProblemDetail에 그대로 더할 값이다 (예: 409의 기존 종목 id). 앱이 분기에 쓰는 값만 넣는다.
 */
open class BusinessException(
    val errorCode: ErrorCode,
    detail: String = errorCode.title,
    val properties: Map<String, Any> = emptyMap(),
) : RuntimeException(detail)
