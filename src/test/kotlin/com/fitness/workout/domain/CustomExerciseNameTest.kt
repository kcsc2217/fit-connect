package com.fitness.workout.domain

import com.fitness.common.exception.InvalidInputException
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

/** 회원 종목 이름 규칙 (계획 014, 명세 "규칙과 제약") */
class CustomExerciseNameTest {

    @Test
    fun `앞뒤 공백을 지우고 연속 공백을 하나로 만든다`() {
        // given
        val raw = "  스미스   인클라인  프레스 "

        // when
        val name = CustomExerciseName.parse(raw)

        // then
        assertThat(name.value).isEqualTo("스미스 인클라인 프레스")
    }

    @Test
    fun `한 글자 이름은 거절한다`() {
        // given
        val raw = " 가 "

        // when & then
        assertThrows<InvalidInputException> { CustomExerciseName.parse(raw) }
    }

    @Test
    fun `30자를 넘는 이름은 거절한다`() {
        // given
        val raw = "가".repeat(31)

        // when & then
        assertThrows<InvalidInputException> { CustomExerciseName.parse(raw) }
    }

    @Test
    fun `한글 자음만 있는 이름은 거절한다`() {
        // given
        val raw = "ㅋㅋㅋ"

        // when & then
        assertThrows<InvalidInputException> { CustomExerciseName.parse(raw) }
    }

    @Test
    fun `허용하지 않은 기호가 있으면 거절한다`() {
        // given
        val raw = "벤치<script>"

        // when & then
        assertThrows<InvalidInputException> { CustomExerciseName.parse(raw) }
    }

    @Test
    fun `도메인 모양의 이름은 거절한다`() {
        // given
        val raw = "프레스 abc.com"

        // when & then
        assertThrows<InvalidInputException> { CustomExerciseName.parse(raw) }
    }

    @Test
    fun `같은 이름 판별 키는 공백을 빼고 영문을 소문자로 바꾼다`() {
        // given
        val raw = "Smith  Incline Press"

        // when
        val name = CustomExerciseName.parse(raw)

        // then
        assertThat(name.key).isEqualTo("smithinclinepress")
    }
}
