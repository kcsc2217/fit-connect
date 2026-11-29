package com.fitness.workout.repository

import com.fitness.support.RepositoryTest
import com.fitness.support.WorkoutFixtures
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertDoesNotThrow
import org.junit.jupiter.api.assertThrows
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.dao.DataIntegrityViolationException

/** 회원 종목 유니크 제약 (계획 014, V7). 서비스의 락이 놓친 경우의 최후 안전망 */
@RepositoryTest
class CustomExerciseConstraintTest @Autowired constructor(
    private val exerciseRepository: ExerciseRepository,
) {

    @Test
    fun `같은 회원이 같은 이름 키의 활성 종목을 두 개 저장하면 유니크 제약 위반 예외가 난다`() {
        // given
        exerciseRepository.saveAndFlush(WorkoutFixtures.customExercise(USER, "TEST_C1", nameKey = "smithpress"))

        // when & then
        assertThrows<DataIntegrityViolationException> {
            exerciseRepository.saveAndFlush(WorkoutFixtures.customExercise(USER, "TEST_C2", nameKey = "smithpress"))
        }
    }

    @Test
    fun `지우면 같은 이름 판별 키가 비어 유니크 제약에 걸리지 않는다`() {
        // given
        val deleted = exerciseRepository.saveAndFlush(WorkoutFixtures.customExercise(USER, "TEST_D1", nameKey = "latpulldown"))
        deleted.deactivate()
        exerciseRepository.saveAndFlush(deleted)

        // when & then
        assertDoesNotThrow {
            exerciseRepository.saveAndFlush(WorkoutFixtures.customExercise(USER, "TEST_D2", nameKey = "latpulldown"))
        }
    }

    @Test
    fun `공용 종목은 이름 키가 없어 서로 겹쳐도 된다`() {
        // given: 공용 종목은 owner_user_id·name_key가 모두 NULL
        exerciseRepository.saveAndFlush(WorkoutFixtures.exercise("TEST_P1"))

        // when
        val second = exerciseRepository.saveAndFlush(WorkoutFixtures.exercise("TEST_P2"))

        // then
        assertThat(second.id).isNotNull()
    }

    companion object {
        private const val USER = 900_101L
    }
}
