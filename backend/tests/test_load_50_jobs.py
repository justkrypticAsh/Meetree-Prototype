import asyncio
import json
from pathlib import Path

import httpx
import pytest

from backend.app.adapters.llm.gemini_adapter import GeminiAdapter
from backend.app.core.config import settings
from backend.app.core.database import get_db_connection
from backend.app.core.schemas import MeetingExtractionPayload, StageMetrics, TranscriptionResult, TranscriptSegment
from backend.app.main import app
from backend.app.services.job_queue import job_manager


class FastStubSTT:
    async def transcribe(
        self, audio_path: Path, speaker_labelling: bool = False, participant_count: int = 2
    ) -> TranscriptionResult:
        await asyncio.sleep(0.01)
        return TranscriptionResult(
            duration_ms=2000,
            language="en/hi",
            segments=[TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=2000, text="Load test sample")],
            full_text="Load test sample",
            engine_used="gemini",
            input_tokens=25,
            output_tokens=10,
            latency_ms=10,
            model_name="gemini-3.5-flash-lite",
        )


class FastStubLLM(GeminiAdapter):
    def __init__(self):
        super().__init__(api_key="stub", model="gemini-3.5-flash-lite")

    async def extract_meeting_mom(self, **kwargs):
        await asyncio.sleep(0.01)
        payload = MeetingExtractionPayload.model_validate(
            {
                "title": kwargs.get("meeting_title") or "Load Test Meeting",
                "summary": "Fast stub summary.",
                "key_points": ["Point 1"],
                "decisions": [],
                "open_questions": [],
                "dependencies": [],
                "action_items": [],
                "connections": [],
                "updated_group_brief": None,
                "suggested_group_name": "Load Group",
                "suggested_meeting_name": kwargs.get("meeting_title") or "Load Test Meeting",
                "brief_60_90s": "Short load test brief.",
            }
        )
        metrics = StageMetrics(
            stage="extraction",
            model_name="gemini-3.5-flash-lite",
            input_tokens=50,
            output_tokens=30,
            latency_ms=10,
            estimated_cost_usd=0.0001,
        )
        return payload, metrics, []


@pytest.mark.asyncio
async def test_50_concurrent_jobs_load_test(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(settings, "RATE_LIMIT_PER_MIN", 500)
    monkeypatch.setattr(settings, "DAILY_JOB_QUOTA", 500)
    monkeypatch.setattr(settings, "MAX_CONCURRENT_JOBS", 10)
    job_manager.stt_factory = lambda model=None: FastStubSTT()
    job_manager.llm_factory = lambda model=None: FastStubLLM()

    await job_manager.start()
    try:
        transport = httpx.ASGITransport(app=app)
        async with httpx.AsyncClient(transport=transport, base_url="http://testserver") as client:
            reg = await client.post("/auth/register-device", json={"attestation_mode": "keychain_hmac"})
            assert reg.status_code == 200
            creds = reg.json()
            headers = {"X-Device-ID": creds["device_id"], "X-Device-Token": creds["device_token"]}

            async def submit_one(idx: int) -> str:
                r = await client.post(
                    "/jobs/meetings",
                    headers={**headers, "Idempotency-Key": f"load-{idx}"},
                    files={"audio": (f"clip_{idx}.wav", b"RIFF0000WAVEfmt ", "audio/wav")},
                    data={"meeting_title": f"Concurrent Meeting {idx}", "duration_ms": "2000"},
                )
                assert r.status_code == 202
                return r.json()["job_id"]

            # Submit 50 concurrent jobs at once
            job_ids = await asyncio.gather(*(submit_one(i) for i in range(50)))
            assert len(set(job_ids)) == 50

            # Poll until all 50 complete
            async def wait_and_ack(job_id: str) -> None:
                for _ in range(100):
                    s = await client.get(f"/jobs/{job_id}", headers=headers)
                    assert s.status_code == 200
                    body = s.json()
                    if body["status"] == "completed":
                        assert body["result"]["extraction"]["title"].startswith("Concurrent Meeting")
                        ack = await client.post(f"/jobs/{job_id}/ack", headers=headers)
                        assert ack.status_code == 200
                        assert ack.json()["deleted"] is True
                        return
                    assert body["status"] != "failed", f"Job failed: {body}"
                    await asyncio.sleep(0.05)
                raise AssertionError(f"Job {job_id} timed out before completion")

            await asyncio.gather(*(wait_and_ack(jid) for jid in job_ids))

            conn = get_db_connection()
            remaining_jobs = conn.execute("SELECT COUNT(*) AS cnt FROM jobs").fetchone()["cnt"]
            usage_count = conn.execute("SELECT COUNT(*) AS cnt FROM usage_logs").fetchone()["cnt"]
            conn.close()
            assert remaining_jobs == 0
            assert usage_count >= 50
            assert list(Path(settings.UPLOAD_DIR).glob("*.enc")) == []
    finally:
        await job_manager.stop()
