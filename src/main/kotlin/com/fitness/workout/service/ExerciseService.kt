package com.fitness.workout.service

import com.fitness.common.type.Equipment
import com.fitness.workout.domain.BodyPart
import com.fitness.workout.domain.Exercise
import com.fitness.workout.repository.ExerciseRepository
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional

/**
 * 종목 사전의 공개 창구. 다른 모듈(routine 등)은 저장소가 아니라 이 서비스를 쓴다.
 * 회원에게 보이는 종목은 공용 종목 + 그 회원이 만든 종목이다 (FR-26, 계획 014).
 */
@Service
@Transactional(readOnly = true)
class ExerciseService(
    private val exerciseRepository: ExerciseRepository,
) {

    /**
     * LLM에 넘길 후보 종목: 사용자가 필요한 장비를 모두 가진 활성 종목. 맨몸 종목은 항상 포함된다.
     * 사용자 장비는 호출하는 쪽이 user 모듈에서 받아 넘긴다 (user 테이블을 조인하지 않음).
     */
    fun findCandidates(userId: Long, bodyParts: Collection<BodyPart>, equipments: Collection<Equipment>): List<Exercise> {
        if (bodyParts.isEmpty()) return emptyList()
        // 장비 목록이 비면 NOT IN ()이 잘못된 SQL이 되므로 맨몸 종목 쿼리로 분기
        return if (equipments.isEmpty()) {
            exerciseRepository.findActiveBodyweight(userId, bodyParts)
        } else {
            exerciseRepository.findActiveOwning(userId, bodyParts, equipments)
        }
    }

    /** 종목 사전: 공용 + 그 회원의 활성 종목, 부위·id 순 */
    fun findAllActive(userId: Long): List<Exercise> = exerciseRepository.findVisibleActive(userId)

    /** 그 회원이 기록할 수 있는 활성 종목 id: 공용 + 그 회원 종목 (동기화 검증용) */
    fun activeIds(userId: Long): Set<Long> = exerciseRepository.findVisibleActiveIds(userId).toSet()

    /** 종목 id → code (응답의 사진 code용, 한 번에 읽는다) */
    fun codesOf(ids: Collection<Long>): Map<Long, String> =
        if (ids.isEmpty()) emptyMap() else exerciseRepository.findAllById(ids).associate { it.id!! to it.code }
}
