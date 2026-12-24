import asyncio
import json
import logging
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Dict, Optional

from backend.app.adapters.llm import get_llm_adapter
from backend.app.adapters.llm.base import BaseLLMAdapter
from backend.app.adapters.llm.gemini_adapter import estimate_cost_usd
from backend.app.adapters.stt import get_stt_adapter
from backend.app.adapters.stt.base import BaseSTTAdapter
from backend.app.core.config import settings
from backend.app.core.database import get_db_connection
from backend.app.core.schemas import (
    EvalRunMetrics,
    JobAckResponse,
    JobCreatedResponse,
    JobStatusResponse,
    MeetingJobResult,
    RunningBrief,
    StageMetrics,
    TranscriptSegment,
    TranscriptionResult,
)
from backend.app.core.security import (
    consume_daily_quota,
    decrypt_ephemeral_bytes,
    encrypt_ephemeral_bytes,
    secure_delete_file,
)

logger = logging.getLogger(__name__)


class JobQueueManager:
    """
    Stateless ephemeral job processor:
    upload -> queue -> process -> result -> phone acks -> hard delete (or 24h TTL reaper).
    """

    def __init__(self) -> None:
        self._queue: Optional[asyncio.Queue[str]] = None
        self._workers: list[asyncio.Task[None]] = []
        self._reaper_task: Optional[asyncio.Task[None]] = None
        self._running = False
        self.stt_factory: Callable[[Optional[str]], BaseSTTAdapter] = get_stt_adapter
        self.llm_factory: Callable[[Optional[str]], BaseLLMAdapter] = get_llm_adapter

    async def start(self) -> None:
        if self._running:
            return
        self._running = True
        self._queue = asyncio.Queue()
        worker_count = max(2, settings.MAX_CONCURRENT_JOBS)
        for idx in range(worker_count):
            self._workers.append(asyncio.create_task(self._worker_loop(idx)))
        self._reaper_task = asyncio.create_task(self._ttl_reaper_loop())
        logger.info(f"JobQueueManager started with {worker_count} workers.")

    async def stop(self) -> None:
        self._running = False
        for t in self._workers:
            t.cancel()
        if self._reaper_task:
            self._reaper_task.cancel()
        self._workers.clear()
        self._reaper_task = None

    def enqueue_meeting_job(
        self,
        device_id: str,
        idempotency_key: Optional[str],
        audio_bytes: Optional[bytes],
        audio_suffix: str,
        payload_dict: Dict[str, Any],
        transcription_engine: str,
        model_name: str,
    ) -> JobCreatedResponse:
        conn = get_db_connection()
        cursor = conn.cursor()

        # Idempotent lookup
        if idempotency_key:
            cursor.execute(
                "SELECT job_id, status, expires_at FROM jobs WHERE device_id = ? AND idempotency_key = ?",
                (device_id, idempotency_key),
            )
            existing = cursor.fetchone()
            if existing:
                conn.close()
                return JobCreatedResponse(
                    job_id=existing["job_id"],
                    status=existing["status"],
                    expires_at=existing["expires_at"],
                )

        conn.close()
        consume_daily_quota(device_id)

        job_id = f"job_{uuid.uuid4().hex}"
        now = datetime.now(timezone.utc)
        expires = now + timedelta(hours=settings.JOB_TTL_HOURS)
        now_str = now.isoformat()
        expires_str = expires.isoformat()

        audio_path_str: Optional[str] = None
        if audio_bytes is not None:
            enc_audio = encrypt_ephemeral_bytes(audio_bytes)
            audio_file = settings.UPLOAD_DIR / f"{job_id}{audio_suffix}.enc"
            audio_file.write_bytes(enc_audio)
            audio_path_str = str(audio_file)

        enc_payload = encrypt_ephemeral_bytes(json.dumps(payload_dict).encode("utf-8"))

        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute(
            """
            INSERT INTO jobs (
                job_id, device_id, idempotency_key, status, stage_message,
                transcription_engine, model_name, input_audio_path, input_payload_enc,
                created_at, updated_at, expires_at
            ) VALUES (?, ?, ?, 'queued', 'Queued for processing', ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                job_id,
                device_id,
                idempotency_key,
                transcription_engine,
                model_name,
                audio_path_str,
                enc_payload,
                now_str,
                now_str,
                expires_str,
            ),
        )
        conn.commit()
        conn.close()

        if self._queue is not None and self._running:
            self._queue.put_nowait(job_id)

        return JobCreatedResponse(job_id=job_id, status="queued", expires_at=expires_str)

    async def process_job_now(self, job_id: str) -> None:
        """Processes a job directly (used by workers and tests)."""
        start_total = time.monotonic()
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT * FROM jobs WHERE job_id = ?", (job_id,))
        row = cursor.fetchone()
        if not row:
            conn.close()
            return

        device_id = row["device_id"]
        engine = row["transcription_engine"]
        model_name = row["model_name"] or settings.GEMINI_MODEL
        audio_enc_path = row["input_audio_path"]
        payload_blob = row["input_payload_enc"]
        conn.close()

        decrypted_audio_tmp: Optional[Path] = None
        try:
            payload_dict = json.loads(decrypt_ephemeral_bytes(payload_blob).decode("utf-8")) if payload_blob else {}

            # Stage 1: Transcription (skip if on-device SpeechAnalyzer segments were uploaded)
            self._update_job_state(job_id, "transcribing", "Transcribing meeting audio...")
            pre_segments = payload_dict.get("transcript_segments")
            if engine == "apple_speech_analyzer" and pre_segments:
                t_start = time.monotonic()
                segments = [TranscriptSegment.model_validate(s) for s in pre_segments]
                full_text = "\n".join(f"{s.speaker_label}: {s.text}" for s in segments)
                dur_ms = int(payload_dict.get("duration_ms", 0))
                if dur_ms == 0 and segments:
                    dur_ms = max(s.end_ms for s in segments)
                transcription = TranscriptionResult(
                    duration_ms=dur_ms,
                    language=str(payload_dict.get("language", "en")),
                    segments=segments,
                    full_text=full_text,
                    engine_used="apple_speech_analyzer",
                    latency_ms=int((time.monotonic() - t_start) * 1000),
                    model_name="apple_speech_analyzer",
                )
            else:
                if not audio_enc_path or not Path(audio_enc_path).exists():
                    raise RuntimeError("Job audio file missing or already deleted.")
                raw_audio = decrypt_ephemeral_bytes(Path(audio_enc_path).read_bytes())
                suffix = payload_dict.get("audio_suffix", ".m4a")
                decrypted_audio_tmp = settings.UPLOAD_DIR / f"{job_id}_tmp{suffix}"
                decrypted_audio_tmp.write_bytes(raw_audio)

                stt_adapter = self.stt_factory(model_name)
                transcription = await stt_adapter.transcribe(
                    decrypted_audio_tmp,
                    speaker_labelling=bool(payload_dict.get("speaker_labelling", False)),
                    participant_count=int(payload_dict.get("participant_count", 2)),
                )

            stt_cost = estimate_cost_usd(
                transcription.model_name or model_name,
                transcription.input_tokens,
                transcription.output_tokens,
            )
            stt_stage = StageMetrics(
                stage="transcription",
                model_name=transcription.model_name or transcription.engine_used,
                input_tokens=transcription.input_tokens,
                output_tokens=transcription.output_tokens,
                latency_ms=transcription.latency_ms,
                estimated_cost_usd=stt_cost,
            )
            self._record_usage(job_id, device_id, stt_stage, "ok")

            # Stage 2: Single-request whole-meeting extraction
            self._update_job_state(job_id, "extracting", "Extracting MoM & updating running brief...")
            brief_obj: Optional[RunningBrief] = None
            if payload_dict.get("group_running_brief"):
                brief_obj = RunningBrief.model_validate(payload_dict["group_running_brief"])

            llm_adapter = self.llm_factory(model_name)
            extraction, ext_stage, validation_errors = await llm_adapter.extract_meeting_mom(
                segments=transcription.segments,
                meeting_title=payload_dict.get("meeting_title"),
                domain=str(payload_dict.get("domain", "General")),
                group_running_brief=brief_obj,
                previous_meeting_id=payload_dict.get("previous_meeting_id"),
                previous_meeting_summary=payload_dict.get("previous_meeting_summary"),
                ocr_context=payload_dict.get("ocr_context"),
                notes_context=payload_dict.get("notes_context"),
            )
            self._record_usage(job_id, device_id, ext_stage, "ok")

            total_latency = int((time.monotonic() - start_total) * 1000)
            metrics = EvalRunMetrics(
                job_id=job_id,
                transcription_engine=transcription.engine_used,
                model_name=model_name,
                stt_latency_ms=stt_stage.latency_ms,
                extraction_latency_ms=ext_stage.latency_ms,
                total_latency_ms=total_latency,
                input_tokens=stt_stage.input_tokens + ext_stage.input_tokens,
                output_tokens=stt_stage.output_tokens + ext_stage.output_tokens,
                estimated_cost_usd=round(stt_stage.estimated_cost_usd + ext_stage.estimated_cost_usd, 6),
                validation_errors=validation_errors,
                stages=[stt_stage, ext_stage],
            )

            job_result = MeetingJobResult(
                job_id=job_id,
                transcription=transcription,
                extraction=extraction,
                metrics=metrics,
            )
            enc_result = encrypt_ephemeral_bytes(job_result.model_dump_json().encode("utf-8"))

            # Delete input audio & input payload right after successful processing; only encrypted result remains until ack
            secure_delete_file(audio_enc_path)
            conn = get_db_connection()
            cursor = conn.cursor()
            cursor.execute(
                """
                UPDATE jobs
                SET status = 'completed',
                    stage_message = 'Ready for device sync',
                    input_audio_path = NULL,
                    input_payload_enc = NULL,
                    result_json_enc = ?,
                    metrics_json = ?,
                    updated_at = ?
                WHERE job_id = ?
                """,
                (
                    enc_result,
                    metrics.model_dump_json(),
                    datetime.now(timezone.utc).isoformat(),
                    job_id,
                ),
            )
            conn.commit()
            conn.close()
        except Exception as exc:
            err_msg = f"{type(exc).__name__}: processing failed"
            logger.error(f"Job {job_id} failed ({type(exc).__name__})")
            self._record_usage(
                job_id,
                device_id,
                StageMetrics(stage="job_error", model_name=model_name),
                "failed",
            )
            secure_delete_file(audio_enc_path)
            conn = get_db_connection()
            cursor = conn.cursor()
            cursor.execute(
                """
                UPDATE jobs
                SET status = 'failed',
                    stage_message = 'Processing failed',
                    input_audio_path = NULL,
                    input_payload_enc = NULL,
                    error_code = ?,
                    error_message = ?,
                    updated_at = ?
                WHERE job_id = ?
                """,
                (type(exc).__name__, str(exc)[:240] or err_msg, datetime.now(timezone.utc).isoformat(), job_id),
            )
            conn.commit()
            conn.close()
        finally:
            if decrypted_audio_tmp is not None:
                secure_delete_file(str(decrypted_audio_tmp))

    def get_job_status(self, job_id: str, device_id: str) -> Optional[JobStatusResponse]:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT * FROM jobs WHERE job_id = ? AND device_id = ?", (job_id, device_id))
        row = cursor.fetchone()
        conn.close()
        if not row:
            return None

        result_obj: Optional[MeetingJobResult] = None
        if row["status"] == "completed" and row["result_json_enc"]:
            raw_json = decrypt_ephemeral_bytes(row["result_json_enc"]).decode("utf-8")
            result_obj = MeetingJobResult.model_validate_json(raw_json)

        return JobStatusResponse(
            job_id=row["job_id"],
            status=row["status"],
            stage_message=row["stage_message"],
            result=result_obj,
            error_code=row["error_code"],
            error_message=row["error_message"],
            created_at=row["created_at"],
            updated_at=row["updated_at"],
            expires_at=row["expires_at"],
        )

    def ack_and_hard_delete(self, job_id: str, device_id: str) -> JobAckResponse:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT input_audio_path FROM jobs WHERE job_id = ? AND device_id = ?", (job_id, device_id))
        row = cursor.fetchone()
        if not row:
            conn.close()
            return JobAckResponse(job_id=job_id, deleted=False)

        secure_delete_file(row["input_audio_path"])
        cursor.execute("DELETE FROM jobs WHERE job_id = ? AND device_id = ?", (job_id, device_id))
        deleted = cursor.rowcount > 0
        conn.commit()
        conn.close()
        return JobAckResponse(job_id=job_id, deleted=deleted)

    def sweep_expired_jobs(self, now_override: Optional[datetime] = None) -> int:
        now_str = (now_override or datetime.now(timezone.utc)).isoformat()
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute("SELECT job_id, input_audio_path FROM jobs WHERE expires_at <= ?", (now_str,))
        rows = cursor.fetchall()
        for r in rows:
            secure_delete_file(r["input_audio_path"])
        cursor.execute("DELETE FROM jobs WHERE expires_at <= ?", (now_str,))
        removed = cursor.rowcount
        conn.commit()
        conn.close()
        return removed

    def _update_job_state(self, job_id: str, status_val: str, message: str) -> None:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute(
            "UPDATE jobs SET status = ?, stage_message = ?, updated_at = ? WHERE job_id = ?",
            (status_val, message, datetime.now(timezone.utc).isoformat(), job_id),
        )
        conn.commit()
        conn.close()

    def _record_usage(self, job_id: str, device_id: str, stage: StageMetrics, status_val: str) -> None:
        conn = get_db_connection()
        cursor = conn.cursor()
        cursor.execute(
            """
            INSERT INTO usage_logs (id, job_id, device_id, stage, model_name, input_tokens, output_tokens, latency_ms, estimated_cost_usd, status, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                f"use_{uuid.uuid4().hex[:12]}",
                job_id,
                device_id,
                stage.stage,
                stage.model_name,
                stage.input_tokens,
                stage.output_tokens,
                stage.latency_ms,
                stage.estimated_cost_usd,
                status_val,
                datetime.now(timezone.utc).isoformat(),
            ),
        )
        conn.commit()
        conn.close()

    async def _worker_loop(self, worker_idx: int) -> None:
        assert self._queue is not None
        while self._running:
            try:
                job_id = await self._queue.get()
                try:
                    await self.process_job_now(job_id)
                finally:
                    self._queue.task_done()
            except asyncio.CancelledError:
                break
            except Exception as exc:
                logger.error(f"Worker {worker_idx} error: {type(exc).__name__}")

    async def _ttl_reaper_loop(self) -> None:
        while self._running:
            try:
                self.sweep_expired_jobs()
                await asyncio.sleep(60.0)
            except asyncio.CancelledError:
                break
            except Exception:
                await asyncio.sleep(60.0)


job_manager = JobQueueManager()
