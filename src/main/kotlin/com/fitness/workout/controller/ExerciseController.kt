package com.fitness.workout.controller

import com.fitness.workout.dto.CreateExerciseRequest
import com.fitness.workout.dto.ExerciseResponse
import com.fitness.workout.service.CustomExerciseService
import com.fitness.workout.service.ExerciseService
import io.swagger.v3.oas.annotations.Operation
import io.swagger.v3.oas.annotations.security.SecurityRequirement
import io.swagger.v3.oas.annotations.tags.Tag
import jakarta.validation.Valid
import org.springframework.http.HttpStatus
import org.springframework.security.core.annotation.AuthenticationPrincipal
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.ResponseStatus
import org.springframework.web.bind.annotation.RestController

@Tag(name = "운동 기록")
@RestController
@RequestMapping("/api/v1/exercises")
class ExerciseController(
    private val exerciseService: ExerciseService,
    private val customExerciseService: CustomExerciseService,
) {

    @Operation(summary = "종목 사전: 공용 + 내 종목 (활성, 부위·id 순)", security = [SecurityRequirement(name = "bearer")])
    @GetMapping
    fun list(@AuthenticationPrincipal userId: Long): List<ExerciseResponse> {
        val exercises = exerciseService.findAllActive(userId)
        val similarCodes = exerciseService.codesOf(exercises.mapNotNull { it.similarExerciseId }.toSet())
        return exercises.map { ExerciseResponse.from(it, similarCodes) }
    }

    @Operation(
        summary = "내 종목 만들기. 같은 clientId로 다시 보내면 처음 만든 종목을 돌려준다",
        security = [SecurityRequirement(name = "bearer")],
    )
    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    fun create(
        @AuthenticationPrincipal userId: Long,
        @Valid @RequestBody request: CreateExerciseRequest,
    ): ExerciseResponse = customExerciseService.create(userId, request)

    @Operation(summary = "내 종목 지우기 (비활성화). 이미 지운 종목도 204", security = [SecurityRequirement(name = "bearer")])
    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    fun delete(@AuthenticationPrincipal userId: Long, @PathVariable id: Long) = customExerciseService.delete(userId, id)
}
