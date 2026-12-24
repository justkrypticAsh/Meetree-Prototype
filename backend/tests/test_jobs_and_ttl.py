import json
import logging
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi.testclient import TestClient

from backend.app.adapters.llm.gemini_adapter import GeminiAdapter
from backend.app.core.config import settings
from backend.app.core.database import get_db_connection
from backend.app.core.logging_config import PrivacyScrubFilter, scrub_text
from backend.app.core.schemas import MeetingExtractionPayload, StageMetrics, TranscriptionResult, TranscriptSegment
from backend.app.main import app
from backend.app.services.job_queue import job_manager


class StubSTT:
    async def transcribe(
        self, audio_path: Path, speaker_labelling: bool = False, participant_count: int = 2
    ) -> TranscriptionResult:
        return TranscriptionResult(
            duration_ms=5000,
            language="hi/en",
            segments=[TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=5000, text="Kal release pakka hai")],
            full_text="Kal release pakka hai",
            engine_used="gemini",
            input_tokens=40,
            output_tokens=15,
            latency_ms=12,
            model_name="gemini-3.5-flash-lite",
        )


class StubLLM(GeminiAdapter):
    def __init__(self):
        super().__init__(api_key="stub", model="gemini-3.5-flash-lite")

    async def extract_meeting_mom(self, **kwargs):
        payload = MeetingExtractionPayload.model_validate(
            {
                "title": kwargs.get("meeting_title") or "Release Check",
                "summary": "Kal release final hai.",
                "key_points": ["Release tomorrow"],
                "decisions": [{"text": "Ship tomorrow", "evidence": "Kal release pakka hai", "time_ms": 0, "uncertain": False}],
                "open_questions": [],
                "dependencies": [],
                "action_items": [],
                "connections": [],
                "updated_group_brief": None,
                "suggested_group_name": "Release",
                "suggested_meeting_name": "Release Check",
                "brief_60_90s": "Kal release final hai aur sab ready hai.",
            }
        )
        metrics = StageMetrics(
            stage="extraction",
            model_name="gemini-3.5-flash-lite",
            input_tokens=100,
            output_tokens=80,
            latency_ms=15,
            estimated_cost_usd=0.00023,
        )
        return payload, metrics, []


def _register_device(client: TestClient) -> dict:
    resp = client.post("/auth/register-device", json={"attestation_mode": "keychain_hmac"})
    assert resp.status_code == 200
    data = resp.json()
    return {"X-Device-ID": data["device_id"], "X-Device-Token": data["device_token"]}


def test_job_ack_hard_deletes_db_and_encrypted_audio():
    job_manager.stt_factory = lambda model=None: StubSTT()
    job_manager.llm_factory = lambda model=None: StubLLM()

    with TestClient(app) as client:
        headers = _register_device(client)
        # Missing auth fails
        unauth = client.post("/jobs/meetings", data={"meeting_title": "Test"})
        assert unauth.status_code == 401

        idem_headers = {**headers, "Idempotency-Key": "idem-key-1"}
        create_resp = client.post(
            "/jobs/meetings",
            headers=idem_headers,
            files={"audio": ("test.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
            data={
                "meeting_title": "Release Sync",
                "duration_ms": "5000",
                "transcription_engine": "gemini",
            },
        )
        assert create_resp.status_code == 202
        job_id = create_resp.json()["job_id"]

        # Idempotent retry returns the same job_id without duplicating
        dup_resp = client.post(
            "/jobs/meetings",
            headers=idem_headers,
            files={"audio": ("test.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
            data={"meeting_title": "Release Sync", "duration_ms": "5000"},
        )
        assert dup_resp.status_code == 202
        assert dup_resp.json()["job_id"] == job_id

        # Poll until completed
        status_data = None
        for _ in range(30):
            s = client.get(f"/jobs/{job_id}", headers=headers)
            assert s.status_code == 200
            status_data = s.json()
            if status_data["status"] == "completed":
                break
        assert status_data is not None and status_data["status"] == "completed"
        assert status_data["result"]["extraction"]["title"] == "Release Sync"

        # Ack hard-deletes DB row and encrypted audio file
        ack_resp = client.post(f"/jobs/{job_id}/ack", headers=headers)
        assert ack_resp.status_code == 200
        assert ack_resp.json()["deleted"] is True

        # Subsequent GET returns 404
        gone = client.get(f"/jobs/{job_id}", headers=headers)
        assert gone.status_code == 404

        conn = get_db_connection()
        row = conn.execute("SELECT COUNT(*) AS cnt FROM jobs").fetchone()
        usage_rows = conn.execute("SELECT * FROM usage_logs WHERE job_id = ?", (job_id,)).fetchall()
        conn.close()
        assert row["cnt"] == 0
        assert len(usage_rows) >= 1
        # Verify usage_logs table holds zero meeting/transcript content columns
        col_names = set(usage_rows[0].keys())
        assert "transcript" not in col_names
        assert "summary" not in col_names
        assert list(Path(settings.UPLOAD_DIR).glob("*.enc")) == []


def test_ttl_reaper_deletes_unacked_jobs_after_24h():
    job_manager.stt_factory = lambda model=None: StubSTT()
    job_manager.llm_factory = lambda model=None: StubLLM()

    with TestClient(app) as client:
        headers = _register_device(client)
        create_resp = client.post(
            "/jobs/meetings",
            headers=headers,
            files={"audio": ("old.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
            data={"meeting_title": "Unacked Old", "duration_ms": "1000"},
        )
        assert create_resp.status_code == 202
        job_id = create_resp.json()["job_id"]

        # Wait briefly until completed or encrypted file present
        for _ in range(20):
            r = client.get(f"/jobs/{job_id}", headers=headers)
            if r.json()["status"] == "completed":
                break

        assert len(list(Path(settings.UPLOAD_DIR).glob(f"{job_id}*"))) <= 1

        # Before 24h: sweep deletes 0
        future_23h = datetime.now(timezone.utc) + timedelta(hours=23)
        assert job_manager.sweep_expired_jobs(now_override=future_23h) == 0

        # After 24h + 1 min: sweep hard-deletes row and file
        future_25h = datetime.now(timezone.utc) + timedelta(hours=24, minutes=1)
        removed = job_manager.sweep_expired_jobs(now_override=future_25h)
        assert removed == 1
        assert list(Path(settings.UPLOAD_DIR).glob("*.enc")) == []
        assert client.get(f"/jobs/{job_id}", headers=headers).status_code == 404


def test_rate_limit_and_daily_quota_enforced(monkeypatch):
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MIN", 2)
    with TestClient(app) as client:
        headers = _register_device(client)
        t_json = json.dumps([{"speaker_label": "Speaker 1", "start_ms": 0, "end_ms": 1000, "text": "hi"}])
        r1 = client.post("/jobs/meetings", headers=headers, data={"transcript_segments_json": t_json})
        r2 = client.post("/jobs/meetings", headers=headers, data={"transcript_segments_json": t_json})
        r3 = client.post("/jobs/meetings", headers=headers, data={"transcript_segments_json": t_json})
        assert r1.status_code == 202
        assert r2.status_code == 202
        assert r3.status_code == 429

    # Quota check with raised rate limit
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MIN", 50)
    monkeypatch.setattr(settings, "DAILY_JOB_QUOTA", 1)
    with TestClient(app) as client:
        headers = _register_device(client)
        t_json = json.dumps([{"speaker_label": "Speaker 1", "start_ms": 0, "end_ms": 1000, "text": "hi"}])
        ok = client.post("/jobs/meetings", headers=headers, data={"transcript_segments_json": t_json})
        over = client.post("/jobs/meetings", headers=headers, data={"transcript_segments_json": t_json})
        assert ok.status_code == 202
        assert over.status_code == 429


def test_privacy_log_scrubber_strips_keys_tokens_and_emails():
    sample = "Error calling key=AIzaSyA1234567890abcdefghij and Bearer my.secret.jwt for rohan@example.com"
    cleaned = scrub_text(sample)
    assert "AIza" not in cleaned
    assert "my.secret.jwt" not in cleaned
    assert "rohan@example.com" not in cleaned

    rec = logging.LogRecord("test", logging.INFO, __file__, 1, sample, (), None)
    flt = PrivacyScrubFilter()
    assert flt.filter(rec) is True
    assert "AIza" not in rec.msg
    assert "rohan@example.com" not in rec.msg
