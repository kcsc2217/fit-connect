package com.fitness.workout.domain

import com.fitness.common.entity.BaseTimeEntity
import com.fitness.common.type.Experience
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.EnumType
import jakarta.persistence.Enumerated
import jakarta.persistence.GeneratedValue
import jakarta.persistence.GenerationType
import jakarta.persistence.Id
import jakarta.persistence.Index
import jakarta.persistence.Table
import jakarta.persistence.UniqueConstraint
import java.util.UUID

/**
 * 종목 사전. 초기 데이터는 free-exercise-db에서 고른 종목(docs/data/exercises.csv)이다.
 * 회원이 만든 종목(FR-26, 계획 014)도 같은 테이블에 두고 [ownerUserId]로 구분한다 (NULL이면 공용).
 */
@Entity
@Table(
    name = "exercise",
    // LLM 출력과 평가가 code로 종목을 찾는다
    uniqueConstraints = [
        UniqueConstraint(name = "uk_exercise_code", columnNames = ["code"]),
        // 같은 회원의 만들기 재시도와 같은 이름을 막는 최후 안전망. 공용 종목은 NULL이라 걸리지 않는다
        UniqueConstraint(name = "uk_exercise_owner_client", columnNames = ["owner_user_id", "client_id"]),
        UniqueConstraint(name = "uk_exercise_owner_name", columnNames = ["owner_user_id", "name_key"]),
    ],
    indexes = [
        Index(name = "idx_exercise_body_part_active", columnList = "body_part, active"),
        Index(name = "idx_exercise_owner_active", columnList = "owner_user_id, active"),
    ],
)
class Exercise(

    @Column(nullable = false, length = 50)
    val code: String,

    @Column(nullable = false, length = 50)
    var nameKo: String,

    @Column(nullable = false, length = 100)
    var nameEn: String,

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    var bodyPart: BodyPart,

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    var loadType: LoadType,

    // 권장 최소 경력
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    var minLevel: Experience,

    // 다관절 운동 여부 (순서 배치용)
    @Column(nullable = false)
    var compound: Boolean,

    @Column(nullable = false)
    var defaultRestSec: Short,

    // 비활성 종목은 후보에서 제외
    @Column(nullable = false)
    var active: Boolean = true,

    // free-exercise-db 원본 ID (자세 설명·이미지 연결용)
    @Column(length = 100)
    var sourceId: String? = null,

    // NULL이면 공용, 값이 있으면 그 회원 전용 (user 모듈 참조, FK 없음)
    val ownerUserId: Long? = null,

    // 앱이 만든 UUID (만들기 재시도 판별). 공용 종목은 NULL
    val clientId: UUID? = null,

    // 정규화한 이름 (같은 이름 판별). 공용 종목과 지운 종목은 NULL
    @Column(length = 50)
    var nameKey: String? = null,

    // 비슷한 공용 종목 (사진·분류). 같은 모듈이라 FK가 있다
    val similarExerciseId: Long? = null,

) : BaseTimeEntity() {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null
        protected set

    val custom: Boolean get() = ownerUserId != null

    /** 회원 종목 지우기: 비활성으로 바꾸고 같은 이름을 다시 쓸 수 있게 이름 키를 비운다. 행은 남아 지난 기록이 유효하다 */
    fun deactivate() {
        active = false
        nameKey = null
    }

    companion object {
        /** 회원 종목. 입력하지 않는 값은 서버가 채운다 (명세 결정 5·6) */
        fun custom(
            ownerUserId: Long,
            clientId: UUID,
            code: String,
            name: CustomExerciseName,
            bodyPart: BodyPart,
            loadType: LoadType,
            compound: Boolean,
            similarExerciseId: Long?,
        ) = Exercise(
            code = code,
            nameKo = name.value,
            nameEn = name.value,
            bodyPart = bodyPart,
            loadType = loadType,
            minLevel = Experience.BEGINNER,
            compound = compound,
            defaultRestSec = if (compound) 120 else 90,
            ownerUserId = ownerUserId,
            clientId = clientId,
            nameKey = name.key,
            similarExerciseId = similarExerciseId,
        )
    }
}
