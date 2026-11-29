package com.fitness.workout.repository

import com.fitness.common.type.Equipment
import com.fitness.workout.domain.BodyPart
import com.fitness.workout.domain.Exercise
import org.springframework.data.jpa.repository.JpaRepository
import org.springframework.data.jpa.repository.Query
import java.time.Instant
import java.util.UUID

/**
 * 종목 사전. 회원 종목(FR-26)이 같은 테이블에 있으므로, 회원에게 보여 주는 조회는 반드시
 * "공용(owner_user_id IS NULL)이거나 그 회원 것" 조건을 건다 (계획 014).
 */
interface ExerciseRepository : JpaRepository<Exercise, Long> {

    fun findByCode(code: String): Exercise?

    // 종목 사전 (계획 011): 공용 + 그 회원 종목. body_part는 VARCHAR라 이름의 알파벳 순으로 정렬된다
    @Query(
        """
        SELECT e FROM Exercise e
        WHERE e.active = true AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId)
        ORDER BY e.bodyPart, e.id
        """,
    )
    fun findVisibleActive(userId: Long): List<Exercise>

    // 동기화 검증용 활성 종목 id: 공용 + 그 회원 종목
    @Query("SELECT e.id FROM Exercise e WHERE e.active = true AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId)")
    fun findVisibleActiveIds(userId: Long): List<Long>

    // 필요한 장비를 모두 가진 활성 종목 (필요 장비가 없는 맨몸 종목 포함). equipments는 비어 있으면 안 된다.
    // 회원 종목은 장비 행이 없어 맨몸 종목처럼 항상 포함된다 (내 헬스장 기구라 가지고 있다고 본다)
    @Query(
        """
        SELECT e FROM Exercise e
        WHERE e.active = true AND e.bodyPart IN :bodyParts
          AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId)
          AND NOT EXISTS (
            SELECT 1 FROM ExerciseEquipment ee
            WHERE ee.id.exerciseId = e.id AND ee.id.equipment NOT IN :equipments
          )
        """,
    )
    fun findActiveOwning(userId: Long, bodyParts: Collection<BodyPart>, equipments: Collection<Equipment>): List<Exercise>

    // 필요 장비가 없는 활성 종목 (맨몸·회원 종목)
    @Query(
        """
        SELECT e FROM Exercise e
        WHERE e.active = true AND e.bodyPart IN :bodyParts
          AND (e.ownerUserId IS NULL OR e.ownerUserId = :userId)
          AND NOT EXISTS (SELECT 1 FROM ExerciseEquipment ee WHERE ee.id.exerciseId = e.id)
        """,
    )
    fun findActiveBodyweight(userId: Long, bodyParts: Collection<BodyPart>): List<Exercise>

    // 만들기 재시도 판별
    fun findByOwnerUserIdAndClientId(ownerUserId: Long, clientId: UUID): Exercise?

    // 같은 이름 판별 (지운 종목은 name_key가 NULL이라 걸리지 않는다)
    fun findByOwnerUserIdAndNameKey(ownerUserId: Long, nameKey: String): Exercise?

    // 활성 종목 상한
    fun countByOwnerUserIdAndActiveTrue(ownerUserId: Long): Long

    // 회원이 만든 종목 수 (지운 종목 포함)
    fun countByOwnerUserId(ownerUserId: Long): Long

    // 만들기 속도 제한: 최근 만든 행 수 (지운 종목 포함)
    fun countByOwnerUserIdAndCreatedAtAfter(ownerUserId: Long, since: Instant): Long
}
