package com.fitness.workout.domain

import com.fitness.common.exception.InvalidInputException

/**
 * 회원 종목 이름 (명세 "규칙과 제약"). [value]는 화면에 보일 이름, [key]는 같은 이름 판별용.
 * 규칙에 맞지 않으면 [parse]가 InvalidInputException("nameKo")를 던진다.
 * 회원 종목 이름은 LLM 프롬프트에도 들어가는 믿을 수 없는 입력이라, 허용 문자를 좁게 둔다.
 */
class CustomExerciseName private constructor(val value: String, val key: String) {

    companion object {
        const val MIN_LENGTH = 2
        const val MAX_LENGTH = 30

        // 완성형 한글·영문·숫자·공백과 - ( ) . / 만. 한글 자모(ㅋ, ㅏ)는 완성형 범위가 아니라 거절된다
        private val ALLOWED = Regex("^[가-힣A-Za-z0-9 ()\\-./]+$")

        // 링크 모양: www. 또는 "글자.영문 2자 이상" (abc.com, x.kr). 3.5kg 같은 숫자 소수는 걸리지 않는다
        private val DOMAIN_LIKE = Regex("(?i)(www\\.|[a-z0-9-]+\\.[a-z]{2,})")
        private val SPACES = Regex("\\s+")

        fun parse(raw: String): CustomExerciseName {
            val value = raw.trim().replace(SPACES, " ")
            val reason = when {
                value.length !in MIN_LENGTH..MAX_LENGTH -> "이름은 ${MIN_LENGTH}~${MAX_LENGTH}자로 입력해 주세요"
                !ALLOWED.matches(value) -> "한글·영문·숫자와 - ( ) . / 만 쓸 수 있어요"
                DOMAIN_LIKE.containsMatchIn(value) -> "링크는 이름에 쓸 수 없어요"
                else -> null
            }
            if (reason != null) throw InvalidInputException("nameKo", reason)
            return CustomExerciseName(value, value.replace(" ", "").lowercase())
        }
    }
}
