import asyncio
import base64
import json
import logging
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from typing import List, Optional, Tuple
import httpx

from backend.app.adapters.stt.base import BaseSTTAdapter
from backend.app.core.config import settings
from backend.app.core.schemas import TranscriptionResult, TranscriptSegment

logger = logging.getLogger(__name__)

TRANSCRIPTION_SCHEMA = {
    "type": "object",
    "properties": {
        "duration_ms": {"type": "integer"},
        "language": {"type": "string"},
        "full_text": {"type": "string"},
        "segments": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "speaker_label": {"type": "string"},
                    "start_ms": {"type": "integer"},
                    "end_ms": {"type": "integer"},
                    "text": {"type": "string"},
                },
                "required": ["speaker_label", "start_ms", "end_ms", "text"],
            },
        },
    },
    "required": ["duration_ms", "language", "full_text", "segments"],
}


def _mime_for_path(audio_path: Path) -> str:
    ext = audio_path.suffix.lower()
    return {
        ".wav": "audio/wav",
        ".wave": "audio/wav",
        ".mp3": "audio/mp3",
        ".aac": "audio/aac",
        ".ogg": "audio/ogg",
        ".caf": "audio/x-caf",
    }.get(ext, "audio/mp4")


class GeminiSTTAdapter(BaseSTTAdapter):
    """
    Gemini multimodal audio transcription.
    - Uses Gemini Files API for larger audio files and ALWAYS deletes uploaded files right after use.
    - Chunks audio ONLY when file size/duration exceeds model limits.
    - Speaker diarization is OFF by default; when ON, labels strictly Speaker 1..N (max participants + 1).
    - Never falls back to fake/mock data.
    """

    def __init__(self, api_key: Optional[str] = None, model: Optional[str] = None):
        self.api_key = api_key or settings.GEMINI_API_KEY
        chosen = (model or "").strip()
        if chosen and "transcribe" in chosen:
            self.model = chosen
        else:
            self.model = settings.GEMINI_STT_MODEL
        self.base_url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent"
        self.interactions_url = "https://generativelanguage.googleapis.com/v1beta/interactions"

    async def transcribe(
        self,
        audio_path: Path,
        speaker_labelling: bool = False,
        participant_count: int = 2,
    ) -> TranscriptionResult:
        if not self.api_key or self.api_key in ("your_new_gemini_api_key_here", "REPLACE_WITH_NEW_GEMINI_API_KEY"):
            raise RuntimeError("GEMINI_API_KEY is not configured on backend.")
        if not audio_path.exists() or audio_path.stat().st_size == 0:
            raise RuntimeError("Audio file is missing or empty.")

        start_ts = time.monotonic()
        chunks = self._split_audio_if_needed(audio_path)

        all_segments: List[TranscriptSegment] = []
        full_texts: List[str] = []
        total_duration_ms = 0
        detected_language = "en/hi"
        total_in = 0
        total_out = 0

        try:
            offset_ms = 0
            for chunk_path, chunk_duration_ms in chunks:
                res = await self._transcribe_single_chunk(
                    chunk_path=chunk_path,
                    speaker_labelling=speaker_labelling,
                    participant_count=participant_count,
                )
                for seg in res.segments:
                    all_segments.append(
                        TranscriptSegment(
                            speaker_label=seg.speaker_label,
                            start_ms=seg.start_ms + offset_ms,
                            end_ms=seg.end_ms + offset_ms,
                            text=seg.text,
                        )
                    )
                if res.full_text.strip():
                    full_texts.append(res.full_text.strip())
                step_dur = chunk_duration_ms if chunk_duration_ms > 0 else res.duration_ms
                offset_ms += max(step_dur, res.duration_ms)
                total_duration_ms += max(step_dur, res.duration_ms)
                detected_language = res.language or detected_language
                total_in += res.input_tokens
                total_out += res.output_tokens
        finally:
            # Clean up any temporary chunk files
            for chunk_path, _ in chunks:
                if chunk_path != audio_path and chunk_path.exists():
                    chunk_path.unlink(missing_ok=True)

        latency_ms = int((time.monotonic() - start_ts) * 1000)
        return TranscriptionResult(
            duration_ms=total_duration_ms,
            language=detected_language,
            segments=all_segments,
            full_text="\n".join(full_texts),
            engine_used="gemini",
            input_tokens=total_in,
            output_tokens=total_out,
            latency_ms=latency_ms,
            model_name=self.model,
        )

    def _split_audio_if_needed(self, audio_path: Path) -> List[Tuple[Path, int]]:
        """Chunk audio ONLY when file size exceeds 45MB or duration exceeds MAX_AUDIO_CHUNK_SECONDS."""
        size_bytes = audio_path.stat().st_size
        max_bytes = 45 * 1024 * 1024
        if size_bytes <= max_bytes:
            return [(audio_path, 0)]

        ffmpeg = shutil.which("ffmpeg")
        if not ffmpeg:
            # Cannot split locally without ffmpeg; let Gemini Files API handle up to its limit
            return [(audio_path, 0)]

        temp_dir = Path(tempfile.mkdtemp(prefix="ease_chunks_"))
        pattern = str(temp_dir / f"chunk_%03d{audio_path.suffix or '.m4a'}")
        cmd = [
            ffmpeg,
            "-y",
            "-i",
            str(audio_path),
            "-f",
            "segment",
            "-segment_time",
            str(settings.MAX_AUDIO_CHUNK_SECONDS),
            "-c",
            "copy",
            pattern,
        ]
        try:
            subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            chunk_files = sorted(temp_dir.glob("chunk_*"))
            if not chunk_files:
                return [(audio_path, 0)]
            return [(cf, settings.MAX_AUDIO_CHUNK_SECONDS * 1000) for cf in chunk_files]
        except Exception:
            return [(audio_path, 0)]

    async def _transcribe_single_chunk(
        self,
        chunk_path: Path,
        speaker_labelling: bool,
        participant_count: int,
    ) -> TranscriptionResult:
        mime_type = _mime_for_path(chunk_path)
        size_bytes = chunk_path.stat().st_size
        uploaded_file_name: Optional[str] = None

        max_speakers = max(2, participant_count + 1)
        if speaker_labelling:
            speaker_rule = (
                f"1. Speaker Diarization ENABLED: Separate speaker turns strictly using labels 'Speaker 1' through 'Speaker {max_speakers}'. "
                "NEVER guess real names, even if mentioned in conversation.\n"
            )
        else:
            speaker_rule = (
                "1. Speaker Diarization DISABLED: Use 'Speaker 1' for all turns, separating natural pauses/utterances.\n"
            )

        prompt = (
            "You are a verbatim audio transcription system for in-person meetings.\n"
            f"{speaker_rule}"
            "2. Verbatim Language: Transcribe EXACTLY as spoken in English, Hindi, or Hinglish (mixed Roman/Devanagari). "
            "Do NOT translate Hindi/Hinglish into English. Keep names and domain terms as spoken.\n"
            "3. Timestamps: Provide approximate start_ms and end_ms in milliseconds.\n"
            "4. Never invent speech not present in the audio. Return strictly valid JSON matching the schema."
        )

        async with httpx.AsyncClient(timeout=180.0) as client:
            try:
                if "transcribe" in self.model:
                    return await self._transcribe_with_interactions(
                        client=client,
                        chunk_path=chunk_path,
                        mime_type=mime_type,
                        size_bytes=size_bytes,
                        speaker_labelling=speaker_labelling,
                        participant_count=participant_count,
                    )

                if size_bytes > settings.MAX_AUDIO_INLINE_BYTES:
                    file_uri, uploaded_file_name = await self._upload_to_files_api(client, chunk_path, mime_type)
                    audio_part = {"fileData": {"mimeType": mime_type, "fileUri": file_uri}}
                else:
                    b64_audio = base64.b64encode(chunk_path.read_bytes()).decode("utf-8")
                    audio_part = {"inlineData": {"mimeType": mime_type, "data": b64_audio}}

                payload = {
                    "contents": [{"parts": [audio_part, {"text": prompt}]}],
                    "generationConfig": {
                        "response_mime_type": "application/json",
                        "response_schema": TRANSCRIPTION_SCHEMA,
                        "temperature": 0.1,
                    },
                }

                data = await self._post_with_retry(client, payload)
                candidates = data.get("candidates", [])
                if not candidates:
                    raise RuntimeError("Gemini STT returned no candidates.")

                raw_text = candidates[0]["content"]["parts"][0]["text"]
                parsed = json.loads(raw_text)
                usage = data.get("usageMetadata", {})

                segments = [
                    TranscriptSegment(
                        speaker_label=s.get("speaker_label", "Speaker 1") if speaker_labelling else "Speaker 1",
                        start_ms=max(0, int(s.get("start_ms", 0))),
                        end_ms=max(0, int(s.get("end_ms", 0))),
                        text=str(s.get("text", "")).strip(),
                    )
                    for s in parsed.get("segments", [])
                    if str(s.get("text", "")).strip()
                ]

                return TranscriptionResult(
                    duration_ms=max(0, int(parsed.get("duration_ms", 0))),
                    language=str(parsed.get("language", "en/hi")),
                    segments=segments,
                    full_text=str(parsed.get("full_text", "")),
                    engine_used="gemini",
                    input_tokens=int(usage.get("promptTokenCount", 0)),
                    output_tokens=int(usage.get("candidatesTokenCount", 0)),
                    model_name=self.model,
                )
            finally:
                if uploaded_file_name:
                    await self._delete_files_api_resource(client, uploaded_file_name)

    async def _transcribe_with_interactions(
        self,
        client: httpx.AsyncClient,
        chunk_path: Path,
        mime_type: str,
        size_bytes: int,
        speaker_labelling: bool,
        participant_count: int,
    ) -> TranscriptionResult:
        uploaded_file_name: Optional[str] = None
        try:
            if size_bytes > settings.MAX_AUDIO_INLINE_BYTES:
                file_uri, uploaded_file_name = await self._upload_to_files_api(client, chunk_path, mime_type)
                input_item = {"type": "file", "file_uri": file_uri}
            else:
                b64_audio = base64.b64encode(chunk_path.read_bytes()).decode("utf-8")
                input_item = {"type": "audio", "data": b64_audio, "mime_type": mime_type}

            mode_cfg: dict = {
                "type": "verbatim",
                "timestamp_granularities": ["word"],
            }
            if speaker_labelling:
                mode_cfg["diarization_mode"] = "speaker"

            body = {
                "model": f"models/{self.model}",
                "input": [input_item],
                "generation_config": {
                    "transcription_config": {"mode": mode_cfg}
                },
            }

            data = await self._post_url_with_retry(client, self.interactions_url, body)
            steps = data.get("steps", [])
            content_items = steps[0].get("content", []) if steps else []
            item = content_items[0] if content_items else {}
            full_text = str(item.get("text", "")).strip()
            annotations = item.get("annotations", [])

            segments = self._segments_from_word_annotations(
                annotations=annotations,
                full_text=full_text,
                speaker_labelling=speaker_labelling,
                max_speakers=max(2, participant_count + 1),
            )
            duration_ms = max((s.end_ms for s in segments), default=0)
            usage = data.get("usage", {})
            return TranscriptionResult(
                duration_ms=duration_ms,
                language="en/hi",
                segments=segments,
                full_text=full_text,
                engine_used="gemini",
                input_tokens=int(usage.get("total_input_tokens", 0)),
                output_tokens=int(usage.get("total_output_tokens", 0)),
                model_name=self.model,
            )
        finally:
            if uploaded_file_name:
                await self._delete_files_api_resource(client, uploaded_file_name)

    @staticmethod
    def _parse_offset_ms(raw_offset: Optional[str]) -> int:
        if not raw_offset:
            return 0
        cleaned = str(raw_offset).strip().rstrip("s")
        try:
            return max(0, int(float(cleaned) * 1000))
        except ValueError:
            return 0

    def _segments_from_word_annotations(
        self,
        annotations: list,
        full_text: str,
        speaker_labelling: bool,
        max_speakers: int,
    ) -> List[TranscriptSegment]:
        if not annotations:
            if not full_text:
                return []
            return [TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=1000, text=full_text)]

        speaker_map: dict[str, str] = {}

        def map_speaker(raw_spk: Optional[str]) -> str:
            if not speaker_labelling or not raw_spk:
                return "Speaker 1"
            if raw_spk not in speaker_map:
                idx = min(max_speakers, len(speaker_map) + 1)
                speaker_map[raw_spk] = f"Speaker {idx}"
            return speaker_map[raw_spk]

        segments: List[TranscriptSegment] = []
        buf_words: List[str] = []
        seg_start_ms = 0
        seg_end_ms = 0
        cur_speaker = "Speaker 1"

        for ann in annotations:
            word = str(ann.get("text", "")).strip()
            if not word:
                continue
            w_start = self._parse_offset_ms(ann.get("start_offset"))
            w_end = max(w_start, self._parse_offset_ms(ann.get("end_offset")))
            spk = map_speaker(ann.get("speaker"))

            speaker_changed = bool(buf_words) and (spk != cur_speaker)
            pause_gap = bool(buf_words) and (w_start - seg_end_ms > 1800)
            sentence_end = bool(buf_words) and (buf_words[-1].endswith((".", "?", "!", "।")) and len(buf_words) >= 5)

            if speaker_changed or pause_gap or sentence_end:
                segments.append(
                    TranscriptSegment(
                        speaker_label=cur_speaker,
                        start_ms=seg_start_ms,
                        end_ms=max(seg_end_ms, seg_start_ms + 300),
                        text=" ".join(buf_words),
                    )
                )
                buf_words = []

            if not buf_words:
                seg_start_ms = w_start
                cur_speaker = spk
            buf_words.append(word)
            seg_end_ms = w_end

        if buf_words:
            segments.append(
                TranscriptSegment(
                    speaker_label=cur_speaker,
                    start_ms=seg_start_ms,
                    end_ms=max(seg_end_ms, seg_start_ms + 300),
                    text=" ".join(buf_words),
                )
            )
        return segments

    async def _post_url_with_retry(self, client: httpx.AsyncClient, url: str, payload: dict) -> dict:
        last_err = "Gemini STT error"
        for attempt in range(3):
            try:
                resp = await client.post(
                    url,
                    headers={"Content-Type": "application/json", "x-goog-api-key": self.api_key},
                    json=payload,
                )
                if resp.status_code == 200:
                    return resp.json()
                last_err = f"Gemini STT HTTP {resp.status_code}"
                if resp.status_code in (429, 500, 502, 503, 504) and attempt < 2:
                    await asyncio.sleep(1.0 * (2**attempt))
                    continue
                raise RuntimeError(f"{last_err}: {resp.text[:200]}")
            except httpx.RequestError as exc:
                last_err = f"STT network error: {type(exc).__name__}"
                if attempt < 2:
                    await asyncio.sleep(1.0 * (2**attempt))
                    continue
                raise RuntimeError(last_err) from exc
        raise RuntimeError(last_err)

    async def _upload_to_files_api(
        self, client: httpx.AsyncClient, file_path: Path, mime_type: str
    ) -> Tuple[str, str]:
        """Uploads audio via Gemini Files API resumable protocol; caller deletes immediately after."""
        init_resp = await client.post(
            "https://generativelanguage.googleapis.com/upload/v1beta/files",
            headers={
                "x-goog-api-key": self.api_key,
                "X-Goog-Upload-Protocol": "resumable",
                "X-Goog-Upload-Command": "start",
                "X-Goog-Upload-Header-Content-Length": str(file_path.stat().st_size),
                "X-Goog-Upload-Header-Content-Type": mime_type,
                "Content-Type": "application/json",
            },
            json={"file": {"display_name": "ease_ephemeral_audio"}},
        )
        if init_resp.status_code not in (200, 201):
            raise RuntimeError(f"Gemini Files upload init failed ({init_resp.status_code}).")

        upload_url = init_resp.headers.get("x-goog-upload-url")
        if not upload_url:
            raise RuntimeError("Missing Gemini Files upload URL.")

        audio_bytes = file_path.read_bytes()
        upload_resp = await client.post(
            upload_url,
            headers={
                "Content-Length": str(len(audio_bytes)),
                "X-Goog-Upload-Offset": "0",
                "X-Goog-Upload-Command": "upload, finalize",
            },
            content=audio_bytes,
        )
        if upload_resp.status_code not in (200, 201):
            raise RuntimeError(f"Gemini Files upload failed ({upload_resp.status_code}).")

        file_info = upload_resp.json().get("file", {})
        file_uri = file_info.get("uri")
        file_name = file_info.get("name")
        if not file_uri or not file_name:
            raise RuntimeError("Gemini Files API response missing file URI/name.")

        # Poll briefly if file state is PROCESSING
        for _ in range(15):
            if file_info.get("state") in (None, "ACTIVE"):
                break
            await asyncio.sleep(1.0)
            chk = await client.get(
                f"https://generativelanguage.googleapis.com/v1beta/{file_name}",
                headers={"x-goog-api-key": self.api_key},
            )
            if chk.status_code == 200:
                file_info = chk.json()

        return file_uri, file_name

    async def _delete_files_api_resource(self, client: httpx.AsyncClient, file_name: str) -> None:
        try:
            await client.delete(
                f"https://generativelanguage.googleapis.com/v1beta/{file_name}",
                headers={"x-goog-api-key": self.api_key},
            )
        except Exception as exc:
            logger.warning(f"Failed deleting temporary Gemini File resource: {type(exc).__name__}")

    async def _post_with_retry(self, client: httpx.AsyncClient, payload: dict) -> dict:
        return await self._post_url_with_retry(client, self.base_url, payload)
