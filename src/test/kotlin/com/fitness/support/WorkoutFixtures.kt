package com.fitness.support

import com.fitness.common.type.Experience
import com.fitness.workout.domain.BodyPart
import com.fitness.workout.domain.Exercise
import com.fitness.workout.domain.LoadType
import com.fitness.workout.domain.WorkoutSession
import com.fitness.workout.domain.WorkoutSet
import java.math.BigDecimal
import java.time.Instant
import java.util.UUID

object WorkoutFixtures {

    private val now: Instant = Instant.parse("2026-11-01T09:00:00Z")

    fun exercise(
        code: String,
        bodyPart: BodyPart = BodyPart.CHEST,
        active: Boolean = true,
    ) = Exercise(
        code = code,
        nameKo = "테스트 종목",
        nameEn = "Test Exercise",
        bodyPart = bodyPart,
        loadType = LoadType.BARBELL,
        minLevel = Experience.BEGINNER,
        compound = true,
        defaultRestSec = 120,
        active = active,
    )

    /** 회원 종목 (계획 014). 이름 규칙을 거치지 않고 바로 저장할 때 쓴다 */
    fun customExercise(
        ownerUserId: Long,
        code: String,
        nameKey: String? = code.lowercase(),
        active: Boolean = true,
        clientId: UUID = UUID.randomUUID(),
        similarExerciseId: Long? = null,
    ) = Exercise(
        code = code,
        nameKo = code,
        nameEn = code,
        bodyPart = BodyPart.CHEST,
        loadType = LoadType.MACHINE,
        minLevel = Experience.BEGINNER,
        compound = true,
        defaultRestSec = 120,
        active = active,
        ownerUserId = ownerUserId,
        clientId = clientId,
        nameKey = if (active) nameKey else null,
        similarExerciseId = similarExerciseId,
    )

    fun session(userId: Long, clientId: UUID = UUID.randomUUID()) = WorkoutSession(
        userId = userId,
        clientId = clientId,
        startedAt = now,
        clientUpdatedAt = now,
        serverReceivedAt = now,
    )

    fun set(
        userId: Long,
        sessionId: Long,
        exerciseId: Long,
        clientId: UUID = UUID.randomUUID(),
        weightKg: BigDecimal = BigDecimal("60.00"),
    ) = WorkoutSet(
        userId = userId,
        clientId = clientId,
        sessionId = sessionId,
        exerciseId = exerciseId,
        exerciseOrder = 1,
        setOrder = 1,
        weightKg = weightKg,
        reps = 10,
        completed = true,
        performedAt = now,
        clientUpdatedAt = now,
    )
}
