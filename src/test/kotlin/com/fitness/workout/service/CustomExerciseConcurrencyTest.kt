package com.fitness.workout.service

import com.fitness.common.exception.BusinessException
import com.fitness.common.exception.ErrorCode
import com.fitness.support.AuthTestSupport.uniqueDevId
import com.fitness.support.AuthTestSupport.userIdOf
import com.fitness.support.CustomExerciseTestSupport.createRequest
import com.fitness.support.IntegrationTest
import com.fitness.user.domain.AuthProvider
import com.fitness.user.dto.LoginRequest
import com.fitness.user.security.JwtProvider
import com.fitness.user.service.AuthService
import com.fitness.workout.repository.ExerciseRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit

/**
 * 같은 회원의 동시 만들기 (계획 014). 락 없이 DB 유니크 제약만으로 하나만 생기는지 확인한다
 * ("확인 → 저장" 사이에 다른 요청이 끼어들어도 유니크 위반 → 이긴 쪽 기준 응답). 실제 커밋이 필요해 롤백하지 않는다.
 */
@IntegrationTest
class CustomExerciseConcurrencyTest @Autowired constructor(
    private val customExerciseService: CustomExerciseService,
    private val authService: AuthService,
    private val jwtProvider: JwtProvider,
    private val exerciseRepository: ExerciseRepository,
) {

    private val pool = Executors.newFixedThreadPool(THREADS)

    @AfterEach
    fun tearDown() {
        pool.shutdownNow()
    }

    private fun newUserId(): Long =
        jwtProvider.userIdOf(authService.login(LoginRequest(AuthProvider.DEV, uniqueDevId())).accessToken)

    private fun <T> runTogether(tasks: List<() -> T>): List<Result<T>> {
        val start = CountDownLatch(1)
        val futures: List<Future<Result<T>>> = tasks.map { task -> pool.submit<Result<T>> { start.await(); runCatching(task) } }
        start.countDown()
        return futures.map { it.get(30, TimeUnit.SECONDS) }
    }

    @Test
    fun `같은 이름을 동시에 10번 만들면 하나만 생기고 나머지는 그 종목 id와 함께 409를 받는다`() {
        // given
        val userId = newUserId()
        val tasks = List(THREADS) { { customExerciseService.create(userId, createRequest("동시 머신 프레스")) } }

        // when
        val results = runTogether(tasks)

        // then: 진 요청이 500(다시 던진 유니크 위반·데드락)이 아니라 409 + 이긴 종목 id를 받아야 한다 (리뷰 1)
        val createdId = results.single { it.isSuccess }.getOrThrow().id
        val losers = results.mapNotNull { it.exceptionOrNull() }.map { e ->
            (e as? BusinessException)?.let { "${it.errorCode}:${it.properties["existingExerciseId"]}" } ?: e.javaClass.simpleName
        }
        assertThat(losers).hasSize(THREADS - 1).containsOnly("${ErrorCode.CUSTOM_EXERCISE_DUPLICATE}:$createdId")
    }

    @Test
    fun `같은 clientId를 동시에 10번 보내면 하나만 생기고 모두 같은 종목을 받는다`() {
        // given
        val userId = newUserId()
        val request = createRequest("동시 재시도 프레스", clientId = UUID.randomUUID())
        val tasks = List(THREADS) { { customExerciseService.create(userId, request) } }

        // when
        val results = runTogether(tasks)

        // then
        val ids = results.map { it.getOrThrow().id }.toSet()
        assertThat(ids.size to exerciseRepository.countByOwnerUserId(userId)).isEqualTo(1 to 1L)
    }

    companion object {
        private const val THREADS = 10
    }
}
