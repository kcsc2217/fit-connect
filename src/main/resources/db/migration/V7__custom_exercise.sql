-- 사용자 종목 추가 (FR-26, 계획 014). 같은 exercise 테이블에 회원 전용 종목을 둔다.
-- 공용 종목은 새 컬럼이 모두 NULL이라 유니크 제약에 걸리지 않는다 (MySQL 유니크는 NULL끼리 겹쳐도 된다).
ALTER TABLE exercise
    ADD COLUMN owner_user_id       BIGINT      NULL COMMENT 'NULL이면 공용, 값이 있으면 그 회원 전용 (FR-26)',
    ADD COLUMN client_id           BINARY(16)  NULL COMMENT '앱이 만든 UUID (만들기 재시도 판별)',
    ADD COLUMN name_key            VARCHAR(50) NULL COMMENT '정규화한 이름 (같은 이름 판별). 지우면 NULL',
    ADD COLUMN similar_exercise_id BIGINT      NULL COMMENT '비슷한 공용 종목 (사진·분류)',
    ADD UNIQUE KEY uk_exercise_owner_client (owner_user_id, client_id),
    ADD UNIQUE KEY uk_exercise_owner_name (owner_user_id, name_key),
    ADD KEY idx_exercise_owner_active (owner_user_id, active),
    ADD CONSTRAINT fk_exercise_similar FOREIGN KEY (similar_exercise_id) REFERENCES exercise (id);
