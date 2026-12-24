from pathlib import Path
import pytest

from backend.app.core.config import settings
from backend.app.core.database import init_db
from backend.app.core.security import _rate_buckets
from backend.app.services.job_queue import job_manager


@pytest.fixture(autouse=True)
def isolated_env(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    db_file = tmp_path / "test_ease.db"
    upload_dir = tmp_path / "uploads"
    upload_dir.mkdir(parents=True, exist_ok=True)

    monkeypatch.setattr(settings, "DATABASE_PATH", str(db_file))
    monkeypatch.setattr(settings, "UPLOAD_DIR", upload_dir)
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MIN", 200)
    monkeypatch.setattr(settings, "DAILY_JOB_QUOTA", 500)
    monkeypatch.setattr(settings, "JOB_TTL_HOURS", 24)
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "test-stub-key")

    _rate_buckets.clear()
    init_db()
    yield
    _rate_buckets.clear()
    job_manager.stt_factory = job_manager.__class__().stt_factory
    job_manager.llm_factory = job_manager.__class__().llm_factory
