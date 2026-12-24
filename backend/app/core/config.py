import os
from pathlib import Path
from typing import List
from dotenv import load_dotenv

env_path = Path(__file__).resolve().parent.parent.parent / ".env"
load_dotenv(dotenv_path=env_path)


class Settings:
    # Gemini Configuration (Server-side only, never exposed to client)
    GEMINI_API_KEY: str = os.getenv("GEMINI_API_KEY", "")
    GEMINI_MODEL: str = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")
    GEMINI_STT_MODEL: str = os.getenv("GEMINI_STT_MODEL", "gemini-3.5-transcribe")
    GEMINI_ALLOWED_MODELS: List[str] = [
        m.strip()
        for m in os.getenv(
            "GEMINI_ALLOWED_MODELS",
            "gemini-3.5-flash-lite,gemini-3.5-flash,gemini-3.6-flash,gemini-3.8-flash,gemini-3.1-flash-lite,gemini-3.1-pro-preview",
        ).split(",")
        if m.strip()
    ]
    GEMINI_EMBEDDING_MODEL: str = os.getenv("GEMINI_EMBEDDING_MODEL", "gemini-embedding-001")

    # Security & Ephemeral At-Rest Encryption
    DEVICE_AUTH_SECRET: str = os.getenv("DEVICE_AUTH_SECRET", "ease-dev-secret-change-in-prod")
    SERVER_AT_REST_SECRET: str = os.getenv("SERVER_AT_REST_SECRET", "ease-at-rest-secret-change-in-prod")

    # Ephemeral Paths & Limits
    BASE_DIR: Path = Path(__file__).resolve().parent.parent.parent
    DATABASE_PATH: Path = BASE_DIR / os.getenv("DATABASE_PATH", "ease_ephemeral.db")
    UPLOAD_DIR: Path = BASE_DIR / os.getenv("UPLOAD_DIR", "uploads_ephemeral")
    JOB_TTL_HOURS: int = int(os.getenv("JOB_TTL_HOURS", "24"))
    MAX_CONCURRENT_JOBS: int = int(os.getenv("MAX_CONCURRENT_JOBS", "8"))
    RATE_LIMIT_PER_MIN: int = int(os.getenv("RATE_LIMIT_PER_MIN", "60"))
    DAILY_JOB_QUOTA: int = int(os.getenv("DAILY_JOB_QUOTA", "100"))
    MAX_AUDIO_INLINE_BYTES: int = int(os.getenv("MAX_AUDIO_INLINE_BYTES", str(15 * 1024 * 1024)))
    MAX_AUDIO_CHUNK_SECONDS: int = int(os.getenv("MAX_AUDIO_CHUNK_SECONDS", "2700"))  # 45 min

    # Server Binding
    LOG_LEVEL: str = os.getenv("LOG_LEVEL", "INFO")
    HOST: str = os.getenv("HOST", "0.0.0.0")
    PORT: int = int(os.getenv("PORT", "8000"))

    def is_gemini_configured(self) -> bool:
        return bool(
            self.GEMINI_API_KEY
            and self.GEMINI_API_KEY.strip()
            and self.GEMINI_API_KEY not in ("your_gemini_api_key_here", "your_new_gemini_api_key_here", "REPLACE_WITH_NEW_GEMINI_API_KEY")
        )

    def validate_model(self, requested_model: str | None) -> str:
        if not requested_model:
            return self.GEMINI_MODEL
        cleaned = requested_model.strip()
        if cleaned not in self.GEMINI_ALLOWED_MODELS:
            raise ValueError(f"Model '{cleaned}' is not in the server allowlist.")
        return cleaned


settings = Settings()
settings.UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
