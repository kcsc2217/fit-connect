package com.fitness.workout.dto

import com.fitness.workout.domain.BodyPart
import com.fitness.workout.domain.Exercise
import com.fitness.workout.domain.LoadType
import jakarta.validation.constraints.NotBlank
import java.util.UUID

/** 종목 사전 한 항목. 앱이 기기에 저장해 두고 오프라인에서도 종목을 고른다 */
data class ExerciseResponse(
    val id: Long,
    val code: String,
    val nameKo: String,
    val bodyPart: BodyPart,
    val loadType: LoadType,
    val defaultRestSec: Short,
    // 내가 만든 종목인지 (FR-26)
    val custom: Boolean,
    // 앱이 기기 안 사진을 찾는 code. 공용 종목은 자기 code, 내 종목은 비슷한 공용 종목의 code (없으면 null)
    val imageCode: String?,
) {
    companion object {
        /** [similarCodes]: 비슷한 종목 id → code (목록에서 한 번에 읽어 넘긴다) */
        fun from(e: Exercise, similarCodes: Map<Long, String> = emptyMap()) = ExerciseResponse(
            id = e.id!!,
            code = e.code,
            nameKo = e.nameKo,
            bodyPart = e.bodyPart,
            loadType = e.loadType,
            defaultRestSec = e.defaultRestSec,
            custom = e.custom,
            imageCode = if (e.custom) e.similarExerciseId?.let(similarCodes::get) else e.code,
        )
    }
}

/** 내 종목 만들기 (계획 014). 이름 규칙은 서비스가 정규화한 뒤 검사한다 */
data class CreateExerciseRequest(
    // 앱이 만든 UUID. 같은 값으로 다시 오면 처음 만든 종목을 돌려준다
    val clientId: UUID,
    @field:NotBlank
    val nameKo: String,
    val bodyPart: BodyPart,
    val loadType: LoadType,
    val compound: Boolean,
    // 비슷한 공용 종목 (사진). 선택
    val similarExerciseId: Long? = null,
)
