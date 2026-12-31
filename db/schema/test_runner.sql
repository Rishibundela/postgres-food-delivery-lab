CREATE TABLE IF NOT EXISTS sql_runner_test (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    message TEXT NOT NULL
);

INSERT INTO sql_runner_test (message)
VALUES ('SQL file runner works');