package com.fitness.workout.controller

import com.fasterxml.jackson.databind.ObjectMapper
import com.fitness.support.AuthTestSupport.loginAsDev
import com.fitness.support.AuthTestSupport.userIdOf
import com.fitness.support.CustomExerciseTestSupport.createExercise
import com.fitness.support.CustomExerciseTestSupport.createRequest
import com.fitness.support.CustomExerciseTestSupport.deleteExercise
import com.fitness.support.CustomExerciseTestSupport.exerciseList
import com.fitness.support.CustomExerciseTestSupport.json
import com.fitness.support.IntegrationTest
import com.fitness.support.WorkoutFixtures
import com.fitness.user.security.JwtProvider
import com.fitness.workout.repository.ExerciseRepository
import com.fitness.workout.service.CustomExerciseService
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.redisson.api.RedissonClient
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.test.web.servlet.MockMvc
import java.util.UUID

/** 회원 종목 만들기·지우기 (계획 014). 롤백하지 않으므로 테스트마다 새 개발용 회원을 쓴다 */
@IntegrationTest
class CustomExerciseControllerTest @Autowired constructor(
    private val mockMvc: MockMvc,
    private val objectMapper: ObjectMapper,
    private val jwtProvider: JwtProvider,
    private val exerciseRepository: ExerciseRepository,
    private val redissonClient: RedissonClient,
) {

    private val bench: Long by lazy { exerciseRepository.findByCode("BENCH_PRESS")!!.id!! }

    private data class Member(val access: String, val userId: Long)

    private fun newMember(): Member {
        val access = mockMvc.loginAsDev(objectMapper).accessToken
        return Member(access, jwtProvider.userIdOf(access).also(::clearRateLimit))
    }

    // 테스트 DB는 실행마다 비워져 회원 id가 다시 쓰이지만 Redis 속도 제한 키는 남아 있다 (운영은 id를 다시 쓰지 않는다)
    private fun clearRateLimit(userId: Long) {
        redissonClient.getRateLimiter(CustomExerciseService.rateKey(userId)).delete()
    }

    private fun ownedCount(userId: Long): Long = exerciseRepository.countByOwnerUserId(userId)

    // ---- 만들기 ----

    @Test
    fun `내 종목을 만들면 201과 서버가 채운 값으로 돌려준다`() {
        // given
        val me = newMember()

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest(compound = true))

        // then
        val body = result.json(objectMapper)
        assertThat(
            listOf(
                result.response.status,
                body["code"].asText().matches(Regex("^U[0-9a-f]{32}$")),
                body["defaultRestSec"].asInt(),
                body["custom"].asBoolean(),
            ),
        ).isEqualTo(listOf<Any>(201, true, 120, true))
    }

    @Test
    fun `같은 clientId로 다시 보내면 처음 만든 종목을 그대로 돌려준다`() {
        // given: 두 번째 요청은 이름이 달라도 처음 것을 돌려받는다
        val me = newMember()
        val clientId = UUID.randomUUID()
        val first = mockMvc.createExercise(objectMapper, me.access, createRequest("머신 체스트 프레스", clientId)).json(objectMapper)

        // when
        val again = mockMvc.createExercise(objectMapper, me.access, createRequest("다른 이름", clientId))

        // then
        assertThat(listOf(again.response.status, again.json(objectMapper)["id"].asLong(), ownedCount(me.userId)))
            .isEqualTo(listOf<Any>(201, first["id"].asLong(), 1L))
    }

    @Test
    fun `같은 이름의 내 종목이 있으면 409와 기존 종목 id를 돌려준다`() {
        // given: 공백·대소문자만 다른 이름은 같은 이름이다
        val me = newMember()
        val first = mockMvc.createExercise(objectMapper, me.access, createRequest("Smith Press")).json(objectMapper)

        // when
        val dup = mockMvc.createExercise(objectMapper, me.access, createRequest("smith  press"))

        // then
        val body = dup.json(objectMapper)
        assertThat(listOf(dup.response.status, body["code"].asText(), body["existingExerciseId"].asLong()))
            .isEqualTo(listOf(409, "CUSTOM_EXERCISE_DUPLICATE", first["id"].asLong()))
    }

    @Test
    fun `공용 종목과 같은 이름은 만들 수 있다`() {
        // given: 시드의 "바벨 벤치 프레스"
        val me = newMember()

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest("바벨 벤치 프레스"))

        // then
        assertThat(result.response.status).isEqualTo(201)
    }

    @Test
    fun `활성 종목이 100개면 409로 거절한다`() {
        // given: 상한까지는 API(분당 제한)를 거치지 않고 바로 저장한다
        val me = newMember()
        exerciseRepository.saveAll((1..100).map { WorkoutFixtures.customExercise(me.userId, "TEST_LIMIT_${me.userId}_$it") })

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest("백한번째 종목"))

        // then
        assertThat(result.response.status to result.json(objectMapper)["code"].asText())
            .isEqualTo(409 to "CUSTOM_EXERCISE_LIMIT")
    }

    @Test
    fun `분당 만들기 횟수를 넘으면 429로 거절한다`() {
        // given: 분당 10회까지
        val me = newMember()
        repeat(10) { mockMvc.createExercise(objectMapper, me.access, createRequest("제한 종목 $it")) }

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest("제한 종목 열하나"))

        // then
        assertThat(result.response.status to result.json(objectMapper)["code"].asText())
            .isEqualTo(429 to "TOO_MANY_REQUESTS")
    }

    @Test
    fun `비슷한 종목으로 내 종목이나 없는 종목을 고르면 400으로 거절한다`() {
        // given
        val me = newMember()
        val mine = mockMvc.createExercise(objectMapper, me.access, createRequest("내 머신 프레스")).json(objectMapper)["id"].asLong()

        // when
        val fields = listOf(mine, Long.MAX_VALUE).map { similar ->
            val body = mockMvc.createExercise(objectMapper, me.access, createRequest("비슷한 종목 $similar", similarExerciseId = similar))
                .json(objectMapper)
            body["code"].asText() + ":" + body["errors"]?.get(0)?.get("field")?.asText()
        }

        // then
        assertThat(fields).containsOnly("INVALID_INPUT:similarExerciseId")
    }

    @Test
    fun `비슷한 종목을 고르면 그 종목의 code를 사진 code로 준다`() {
        // given
        val me = newMember()

        // when
        val body = mockMvc.createExercise(
            objectMapper, me.access, createRequest("스미스 벤치 프레스", similarExerciseId = bench),
        ).json(objectMapper)

        // then
        assertThat(body["imageCode"].asText()).isEqualTo("BENCH_PRESS")
    }

    @Test
    fun `이름 규칙을 어기면 400 INVALID_INPUT과 nameKo 오류를 준다`() {
        // given
        val me = newMember()

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest("ㅋㅋ"))

        // then
        val body = result.json(objectMapper)
        assertThat(listOf(result.response.status, body["code"].asText(), body["errors"][0]["field"].asText()))
            .isEqualTo(listOf(400, "INVALID_INPUT", "nameKo"))
    }

    // ---- 지우기 ----

    @Test
    fun `내 종목을 지우면 204이고 목록에서 빠진다`() {
        // given
        val me = newMember()
        val id = mockMvc.createExercise(objectMapper, me.access, createRequest("지울 종목")).json(objectMapper)["id"].asLong()

        // when
        val status = mockMvc.deleteExercise(me.access, id)

        // then
        val listed = mockMvc.exerciseList(objectMapper, me.access).any { it["id"].asLong() == id }
        assertThat(status to listed).isEqualTo(204 to false)
    }

    @Test
    fun `남의 종목이나 공용 종목을 지우면 404다`() {
        // given
        val other = newMember()
        val others = mockMvc.createExercise(objectMapper, other.access, createRequest("남의 종목")).json(objectMapper)["id"].asLong()
        val me = newMember()

        // when
        val statuses = listOf(others, bench).map { mockMvc.deleteExercise(me.access, it) }

        // then
        assertThat(statuses).containsOnly(404)
    }

    @Test
    fun `이미 지운 내 종목을 다시 지우면 204다`() {
        // given
        val me = newMember()
        val id = mockMvc.createExercise(objectMapper, me.access, createRequest("두 번 지울 종목")).json(objectMapper)["id"].asLong()
        mockMvc.deleteExercise(me.access, id)

        // when
        val status = mockMvc.deleteExercise(me.access, id)

        // then
        assertThat(status).isEqualTo(204)
    }

    @Test
    fun `지운 종목과 같은 이름으로 다시 만들 수 있다`() {
        // given
        val me = newMember()
        val id = mockMvc.createExercise(objectMapper, me.access, createRequest("랫풀다운 머신")).json(objectMapper)["id"].asLong()
        mockMvc.deleteExercise(me.access, id)

        // when
        val result = mockMvc.createExercise(objectMapper, me.access, createRequest("랫풀다운 머신"))

        // then
        assertThat(result.response.status).isEqualTo(201)
    }

    // ---- 조회 ----

    @Test
    fun `종목 사전에 공용 종목과 내 종목만 보이고 남의 종목은 보이지 않는다`() {
        // given
        val me = newMember()
        val other = newMember()
        val mine = exerciseRepository.save(WorkoutFixtures.customExercise(me.userId, "TEST_VIS_${me.userId}")).code
        val others = exerciseRepository.save(WorkoutFixtures.customExercise(other.userId, "TEST_VIS_${other.userId}")).code

        // when
        val codes = mockMvc.exerciseList(objectMapper, me.access).map { it["code"].asText() }

        // then
        assertThat(listOf("BENCH_PRESS" in codes, mine in codes, others in codes)).isEqualTo(listOf(true, true, false))
    }
}
