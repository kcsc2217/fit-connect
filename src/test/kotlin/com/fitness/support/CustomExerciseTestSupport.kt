package com.fitness.support

import com.fasterxml.jackson.databind.JsonNode
import com.fasterxml.jackson.databind.ObjectMapper
import com.fitness.workout.domain.BodyPart
import com.fitness.workout.domain.LoadType
import com.fitness.workout.dto.CreateExerciseRequest
import org.springframework.http.HttpHeaders
import org.springframework.http.MediaType
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.delete
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import org.springframework.test.web.servlet.MvcResult
import java.util.UUID

/** 회원 종목 테스트 도우미 (계획 014) */
object CustomExerciseTestSupport {

    fun createRequest(
        nameKo: String = "스미스 인클라인 프레스",
        clientId: UUID = UUID.randomUUID(),
        compound: Boolean = true,
        similarExerciseId: Long? = null,
    ) = CreateExerciseRequest(
        clientId = clientId,
        nameKo = nameKo,
        bodyPart = BodyPart.CHEST,
        loadType = LoadType.MACHINE,
        compound = compound,
        similarExerciseId = similarExerciseId,
    )

    fun MockMvc.createExercise(objectMapper: ObjectMapper, access: String, request: CreateExerciseRequest): MvcResult =
        post("/api/v1/exercises") {
            header(HttpHeaders.AUTHORIZATION, "Bearer $access")
            contentType = MediaType.APPLICATION_JSON
            content = objectMapper.writeValueAsString(request)
        }.andReturn()

    fun MockMvc.deleteExercise(access: String, id: Long): Int =
        delete("/api/v1/exercises/$id") { header(HttpHeaders.AUTHORIZATION, "Bearer $access") }.andReturn().response.status

    fun MockMvc.exerciseList(objectMapper: ObjectMapper, access: String): JsonNode =
        objectMapper.readTree(
            get("/api/v1/exercises") { header(HttpHeaders.AUTHORIZATION, "Bearer $access") }
                .andReturn().response.getContentAsString(Charsets.UTF_8),
        )

    fun MvcResult.json(objectMapper: ObjectMapper): JsonNode =
        objectMapper.readTree(response.getContentAsString(Charsets.UTF_8))
}
