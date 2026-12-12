from functools import lru_cache
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "Vya.pora Sync API"
    app_tagline: str = "Sync it, Trust it...."
    database_url: str = ""
    local_db_path: str = "vyapora_backend.db"
    cors_origins: str = "http://localhost:8080,http://127.0.0.1:8080,http://localhost:3000"
    api_key: str = ""

    model_config = SettingsConfigDict(env_file=".env", env_prefix="VYA_PORA_", extra="ignore")

    @property
    def allowed_origins(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()

