package com.fitness.workout.service

import com.fitness.common.exception.BusinessException
import com.fitness.common.exception.ErrorCode
import com.fitness.common.exception.InvalidInputException
import com.fitness.user.service.UserService
import com.fitness.workout.domain.CustomExerciseName
import com.fitness.workout.domain.Exercise
import com.fitness.workout.dto.CreateExerciseRequest
import com.fitness.workout.dto.ExerciseResponse
import com.fitness.workout.repository.ExerciseRepository
import org.redisson.api.RateIntervalUnit
import org.redisson.api.RateType
import org.redisson.api.RedissonClient
import org.springframework.beans.factory.annotation.Value
import org.springframework.dao.DataIntegrityViolationException
import org.springframework.data.repository.findByIdOrNull
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import org.springframework.transaction.support.TransactionTemplate
import java.time.Duration
import java.util.UUID

/**
 * 회원 종목 만들기·지우기 (FR-26, 계획 014).
 *
 * 락을 쓰지 않는다 (계획 변경 이력). 같은 회원의 동시 요청은 DB 유니크가 정리한다:
 * (owner_user_id, client_id)는 재시도·버튼 두 번을, (owner_user_id, name_key)는 같은 이름을 막고,
 * 위반하면 이긴 쪽 기준으로 같은 응답(처음 것 또는 409)을 준다.
 * 활성 상한(100)은 남용을 막는 대략적인 선이라, 같은 회원이 동시에 보내면 조금 넘을 수 있다 (속도 제한이 넘는 양을 묶는다).
 * 속도 제한은 횟수를 막는다: 지우기는 행을 남기므로, 만들기·지우기를 반복하면 활성 상한과 상관없이 행이 쌓인다.
 */
@Service
class CustomExerciseService(
    private val exerciseRepository: ExerciseRepository,
    private val exerciseService: ExerciseService,
    private val userService: UserService,
    private val redissonClient: RedissonClient,
    private val transactionTemplate: TransactionTemplate,
    @Value("\${fitness.workout.custom-exercise.max-active:100}") private val maxActive: Long,
    @Value("\${fitness.workout.custom-exercise.rate-per-minute:10}") private val ratePerMinute: Long,
) {

    fun create(userId: Long, request: CreateExerciseRequest): ExerciseResponse {
        val name = CustomExerciseName.parse(request.nameKo)

        // 1) 재시도는 속도 제한·락 전에: 연결이 불안정해 다시 보낸 요청이 제한에 걸리지 않게 (값이 달라도 처음 것)
        exerciseRepository.findByOwnerUserIdAndClientId(userId, request.clientId)?.let { return response(it) }

        // 2) 속도 제한 (회원당 분당 N회). trySetRate는 처음 한 번만 설정되고, 쓰지 않으면 키가 사라지게 만료를 건다
        val limiter = redissonClient.getRateLimiter(rateKey(userId))
        limiter.trySetRate(RateType.OVERALL, ratePerMinute, 1, RateIntervalUnit.MINUTES)
        limiter.expire(RATE_KEY_TTL)
        if (!limiter.tryAcquire()) throw BusinessException(ErrorCode.TOO_MANY_REQUESTS)

        // 3) 확인 → 저장. 동시 요청과 겹치면 유니크 위반으로 트랜잭션이 되돌려지고, 이긴 쪽 기준으로 응답한다
        return try {
            transactionTemplate.execute { createInTransaction(userId, request, name) }!!
        } catch (e: DataIntegrityViolationException) {
            resolveConflict(userId, request, name) ?: throw e
        }
    }

    private fun createInTransaction(userId: Long, request: CreateExerciseRequest, name: CustomExerciseName): ExerciseResponse {
        userService.requireRecordable(userId)
        // 재시도 확인을 같은 이름 확인보다 먼저: 같은 요청이 방금 먼저 저장됐으면 409가 아니라 그 종목을 돌려준다
        exerciseRepository.findByOwnerUserIdAndClientId(userId, request.clientId)?.let { return response(it) }
        exerciseRepository.findByOwnerUserIdAndNameKey(userId, name.key)?.let { throw duplicate(it) }
        if (exerciseRepository.countByOwnerUserIdAndActiveTrue(userId) >= maxActive) {
            throw BusinessException(ErrorCode.CUSTOM_EXERCISE_LIMIT)
        }
        val similarId = request.similarExerciseId?.also { id ->
            exerciseRepository.findByIdOrNull(id)?.takeIf { it.ownerUserId == null && it.active }
                ?: throw InvalidInputException("similarExerciseId", "고를 수 없는 종목입니다")
        }
        // code는 사람이 읽는 값이 아니라 무작위로 만든다 (개수로 순번을 매기면 동시 요청이 같은 순번을 받는다)
        val code = CODE_PREFIX + UUID.randomUUID().toString().replace("-", "")
        val saved = exerciseRepository.saveAndFlush(
            Exercise.custom(userId, request.clientId, code, name, request.bodyPart, request.loadType, request.compound, similarId),
        )
        return response(saved)
    }

    private fun resolveConflict(userId: Long, request: CreateExerciseRequest, name: CustomExerciseName): ExerciseResponse? {
        exerciseRepository.findByOwnerUserIdAndClientId(userId, request.clientId)?.let { return response(it) }
        exerciseRepository.findByOwnerUserIdAndNameKey(userId, name.key)?.let { throw duplicate(it) }
        return null
    }

    private fun duplicate(existing: Exercise) = BusinessException(
        ErrorCode.CUSTOM_EXERCISE_DUPLICATE,
        properties = mapOf("existingExerciseId" to existing.id!!),
    )

    private fun response(e: Exercise): ExerciseResponse =
        ExerciseResponse.from(e, exerciseService.codesOf(listOfNotNull(e.similarExerciseId)))

    /** 내 종목만 지운다 (비활성화). 공용·남의 것·없는 종목은 404, 이미 지운 내 종목은 그대로 성공 */
    @Transactional
    fun delete(userId: Long, exerciseId: Long) {
        val exercise = exerciseRepository.findByIdOrNull(exerciseId)?.takeIf { it.ownerUserId == userId }
            ?: throw BusinessException(ErrorCode.EXERCISE_NOT_FOUND)
        exercise.deactivate()
    }

    companion object {
        private const val CODE_PREFIX = "U"
        private const val RATE_KEY_PREFIX = "rate:custom-exercise:"
        private val RATE_KEY_TTL: Duration = Duration.ofMinutes(2)

        /** 회원의 만들기 속도 제한 키 (테스트가 회원 id를 다시 쓸 때 지운다) */
        fun rateKey(userId: Long): String = RATE_KEY_PREFIX + userId
    }
}
