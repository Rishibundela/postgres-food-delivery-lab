from functools import lru_cache
from pathlib import Path
from urllib.parse import quote

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


# Repository root: advanced_pg/
PROJECT_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=PROJECT_ROOT / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    # Map Python attributes to the existing .env variable names.
    pg_host: str = Field(validation_alias="PGHOST")
    pg_port: int = Field(validation_alias="PGPORT")
    pg_database: str = Field(validation_alias="PGDATABASE")
    pg_user: str = Field(validation_alias="PGUSER")
    pg_password: str = Field(validation_alias="PGPASSWORD")

    @property
    def database_url(self) -> str:
        username = quote(self.pg_user, safe="")
        password = quote(self.pg_password, safe="")

        return (
            f"postgresql://{username}:{password}"
            f"@{self.pg_host}:{self.pg_port}/{self.pg_database}"
        )


    @property
    def sqlalchemy_url(self) -> str:
        return self.database_url.replace(
            "postgresql://",
            "postgresql+psycopg://",
            1,
        )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()
