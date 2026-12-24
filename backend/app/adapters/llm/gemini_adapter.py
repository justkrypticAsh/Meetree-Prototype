import asyncio
import json
import logging
import time
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple
import httpx
from pydantic import ValidationError

from backend.app.adapters.llm.base import BaseLLMAdapter
from backend.app.core.config import settings
from backend.app.core.schemas import (
    AskCitation,
    AskMeetingContext,
    AskResponse,
    GroupLinkSuggestionResponse,
    GroupSummaryCandidate,
    MeetingExtractionPayload,
    RunningBrief,
    StageMetrics,
    TranscriptSegment,
)

logger = logging.getLogger(__name__)

# Approximate per-1M token pricing (USD)
MODEL_PRICING_PER_1M: Dict[str, Tuple[float, float]] = {
    "gemini-3.5-transcribe": (0.20, 0.80),
    "gemini-3.5-flash-lite": (0.30, 2.50),
    "gemini-3.5-flash": (0.35, 2.50),
    "gemini-3.6-flash": (0.35, 2.50),
    "gemini-3.8-flash": (0.35, 2.50),
    "gemini-3.1-flash-lite": (0.25, 1.50),
    "gemini-3.1-pro-preview": (1.25, 10.00),
}


def estimate_cost_usd(model_name: str, input_tokens: int, output_tokens: int) -> float:
    in_rate, out_rate = MODEL_PRICING_PER_1M.get(model_name, (0.30, 2.50))
    return round((input_tokens / 1_000_000.0) * in_rate + (output_tokens / 1_000_000.0) * out_rate, 6)


EXTRACTION_SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string"},
        "summary": {"type": "string"},
        "key_points": {"type": "array", "items": {"type": "string"}},
        "decisions": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "text": {"type": "string"},
                    "evidence": {"type": "string"},
                    "time_ms": {"type": "integer"},
                    "uncertain": {"type": "boolean"},
                },
                "required": ["text", "evidence", "time_ms", "uncertain"],
            },
        },
        "open_questions": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "text": {"type": "string"},
                    "evidence": {"type": "string"},
                    "time_ms": {"type": "integer"},
                    "uncertain": {"type": "boolean"},
                },
                "required": ["text", "evidence", "time_ms", "uncertain"],
            },
        },
        "dependencies": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "waiting_person": {"type": "string"},
                    "blocking_person": {"type": "string"},
                    "description": {"type": "string"},
                    "evidence": {"type": "string"},
                    "time_ms": {"type": "integer"},
                    "uncertain": {"type": "boolean"},
                },
                "required": ["waiting_person", "blocking_person", "description", "evidence", "time_ms", "uncertain"],
            },
        },
        "action_items": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "text": {"type": "string"},
                    "evidence": {"type": "string"},
                    "time_ms": {"type": "integer"},
                    "status": {"type": "string", "enum": ["open", "done", "not_relevant"]},
                    "uncertain": {"type": "boolean"},
                },
                "required": ["text", "evidence", "time_ms", "status", "uncertain"],
            },
        },
        "connections": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "type": {"type": "string", "enum": ["CONFIRMS", "CONTRADICTS", "UPDATES"]},
                    "with_meeting_id": {"type": "string"},
                    "note": {"type": "string"},
                    "evidence": {"type": "string"},
                    "time_ms": {"type": "integer"},
                },
                "required": ["type", "with_meeting_id", "note", "evidence", "time_ms"],
            },
        },
        "updated_group_brief": {
            "type": "object",
            "properties": {
                "group_id": {"type": "string"},
                "group_name": {"type": "string"},
                "summary": {"type": "string"},
                "decisions": {"type": "array", "items": {"type": "string"}},
                "open_questions": {"type": "array", "items": {"type": "string"}},
                "commitments": {"type": "array", "items": {"type": "string"}},
                "key_names": {"type": "array", "items": {"type": "string"}},
                "updated_at": {"type": "string"},
            },
            "required": ["group_id", "group_name", "summary", "decisions", "open_questions", "commitments", "key_names", "updated_at"],
        },
        "suggested_group_name": {"type": "string"},
        "suggested_meeting_name": {"type": "string"},
        "brief_60_90s": {"type": "string"},
    },
    "required": [
        "title",
        "summary",
        "key_points",
        "decisions",
        "open_questions",
        "dependencies",
        "action_items",
        "connections",
        "suggested_meeting_name",
        "brief_60_90s",
    ],
}


class GeminiAdapter(BaseLLMAdapter):
    def __init__(self, api_key: Optional[str] = None, model: Optional[str] = None):
        self.api_key = api_key or settings.GEMINI_API_KEY
        self.model = settings.validate_model(model)
        self.base_url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent"

    def _ensure_key(self) -> None:
        if not self.api_key or self.api_key in ("your_new_gemini_api_key_here", "REPLACE_WITH_NEW_GEMINI_API_KEY"):
            raise RuntimeError("GEMINI_API_KEY is not configured on backend.")

    async def extract_meeting_mom(
        self,
        segments: List[TranscriptSegment],
        meeting_title: Optional[str] = None,
        domain: str = "General",
        group_running_brief: Optional[RunningBrief] = None,
        previous_meeting_id: Optional[str] = None,
        previous_meeting_summary: Optional[str] = None,
        ocr_context: Optional[str] = None,
        notes_context: Optional[str] = None,
    ) -> Tuple[MeetingExtractionPayload, StageMetrics, List[str]]:
        """
        Single-request whole-meeting extraction with strict schema validation and 1 retry.
        """
        self._ensure_key()
        start_ts = time.monotonic()
        validation_errors: List[str] = []

        transcript_block = "\n".join(
            f"[{s.start_ms}ms - {s.end_ms}ms] {s.speaker_label}: {s.text}"
            for s in segments
        )
        if not transcript_block.strip():
            raise RuntimeError("Cannot extract MoM from an empty transcript.")

        linked_section = "NOT LINKED TO ANY GROUP. Return connections: [] and updated_group_brief: null."
        if group_running_brief is not None:
            linked_section = (
                f"LINKED GROUP RUNNING BRIEF:\n{group_running_brief.model_dump_json(indent=2)}\n"
                f"Previous Meeting ID: {previous_meeting_id or 'unknown'}\n"
                f"Previous Meeting Summary: {previous_meeting_summary or 'none'}\n"
                "Rules when linked:\n"
                "- Populate 'connections' ONLY for real confirmations, contradictions, or updates compared to the group running brief or previous meeting.\n"
                "- Each connection must set 'with_meeting_id' to the relevant prior meeting id (or previous_meeting_id) and include an exact 'evidence' quote and 'time_ms'.\n"
                "- Return 'updated_group_brief' as a compact, bounded running brief (summary <= 800 chars, <= 8 recent decisions, <= 8 open questions, <= 8 commitments, <= 12 key names) merging prior brief with this meeting."
            )
        elif previous_meeting_id and previous_meeting_summary:
            linked_section = (
                f"LINKED PREVIOUS MEETING (no group brief yet): id={previous_meeting_id}\n"
                f"Summary: {previous_meeting_summary}\n"
                "Populate 'connections' referencing previous_meeting_id if applicable, and populate 'suggested_group_name'."
            )

        extra_context = ""
        if notes_context and notes_context.strip():
            extra_context += f"\nUSER TYPED NOTES:\n{notes_context.strip()}\n"
        if ocr_context and ocr_context.strip():
            extra_context += f"\nATTACHMENT OCR CONTEXT:\n{ocr_context.strip()}\n"

        prompt = f"""
You are EASE, an assistant for in-person meetings focused on connected memory and continuous context.
Domain: {domain}
Provided Title: {meeting_title or '(not provided — suggest a concise title)'}

{linked_section}
{extra_context}

MEETING TRANSCRIPT (WHOLE MEETING):
{transcript_block}

STRICT EXTRACTION RULES:
1. Only extract what was ACTUALLY said in this meeting. NEVER invent decisions, questions, dependencies, or action items. If unsure, set "uncertain": true.
2. Output the exact language the speakers used (English stays English; Hindi/Hinglish stays Hindi/Hinglish; keep names and terms as spoken).
3. Summary must be 3 to 5 crisp lines.
4. Every item in decisions, open_questions, dependencies, action_items, and connections MUST include a short verbatim 'evidence' quote and approximate 'time_ms'.
5. action_items are lightweight follow-ups: return [{{text, evidence, time_ms, status: "open", uncertain}}]. Do NOT add owners to action_items.
6. 'title' and 'suggested_meeting_name': ALWAYS generate a clear, descriptive 3 to 6 word topic title summarizing what was discussed (e.g., "Mumbai Launch Pricing Review", "Hiring Timeline & Sprint Plan"). NEVER use generic placeholders like "Meeting", "Untitled", or timestamps. If a specific custom topic title was provided above, keep or refine it cleanly.
7. 'suggested_group_name': suggest a short group name if not linked yet (else null or existing group name).
8. 'brief_60_90s': write a natural spoken-style 60 to 90 second brief (~130-170 words, plain text without markdown bullets/asterisks) suitable for AVSpeechSynthesizer read-aloud before the next meeting.

Return strictly valid JSON matching the schema.
"""

        total_in = 0
        total_out = 0
        last_error: Optional[Exception] = None

        for attempt in range(2):
            attempt_prompt = prompt
            if attempt == 1 and last_error is not None:
                attempt_prompt += f"\n\nPREVIOUS OUTPUT FAILED VALIDATION: {last_error}. Fix strictly and return valid JSON."

            raw_text, in_tok, out_tok = await self._call_gemini_with_retry(
                attempt_prompt,
                schema=EXTRACTION_SCHEMA,
                response_mime_type="application/json",
            )
            total_in += in_tok
            total_out += out_tok

            try:
                parsed_dict = json.loads(raw_text)
                if group_running_brief is None:
                    parsed_dict["connections"] = []
                    parsed_dict["updated_group_brief"] = None
                else:
                    ub = parsed_dict.get("updated_group_brief")
                    if ub is not None:
                        ub["group_id"] = group_running_brief.group_id
                        ub["group_name"] = ub.get("group_name") or group_running_brief.group_name
                        ub["updated_at"] = datetime.now(timezone.utc).isoformat()
                extraction = MeetingExtractionPayload.model_validate(parsed_dict)
                latency_ms = int((time.monotonic() - start_ts) * 1000)
                metrics = StageMetrics(
                    stage="extraction",
                    model_name=self.model,
                    input_tokens=total_in,
                    output_tokens=total_out,
                    latency_ms=latency_ms,
                    estimated_cost_usd=estimate_cost_usd(self.model, total_in, total_out),
                )
                return extraction, metrics, validation_errors
            except (json.JSONDecodeError, ValidationError) as exc:
                last_error = exc
                validation_errors.append(f"Attempt {attempt + 1}: {str(exc)[:180]}")
                logger.warning(f"Extraction validation failed on attempt {attempt + 1}: {type(exc).__name__}")

        raise RuntimeError(f"Extraction failed schema validation after retry: {validation_errors[-1] if validation_errors else 'unknown'}")

    async def suggest_group_link(
        self,
        meeting_title: str,
        meeting_summary: str,
        candidates: List[GroupSummaryCandidate],
    ) -> GroupLinkSuggestionResponse:
        self._ensure_key()
        if not candidates:
            return GroupLinkSuggestionResponse(suggested_group_id=None, reason="No existing meeting groups.")

        schema = {
            "type": "object",
            "properties": {
                "suggested_group_id": {"type": "string", "nullable": True},
                "reason": {"type": "string"},
            },
            "required": ["reason"],
        }
        cand_text = "\n".join(f"- id={c.group_id} | title={c.title} | summary={c.short_summary}" for c in candidates)
        prompt = (
            f"New unlinked meeting:\nTitle: {meeting_title}\nSummary: {meeting_summary}\n\n"
            f"Candidate Groups:\n{cand_text}\n\n"
            "Return the best matching group_id if this meeting clearly continues one of these groups, "
            "or null if none match. Provide a concise 1-sentence reason."
        )
        raw, _, _ = await self._call_gemini_with_retry(prompt, schema=schema, response_mime_type="application/json")
        data = json.loads(raw)
        valid_ids = {c.group_id for c in candidates}
        gid = data.get("suggested_group_id")
        if gid not in valid_ids:
            gid = None
        return GroupLinkSuggestionResponse(suggested_group_id=gid, reason=str(data.get("reason", "")))

    async def revise_running_brief(
        self,
        group_id: str,
        group_name: str,
        current_brief: RunningBrief,
        corrected_item_type: str,
        original_text: str,
        corrected_text: str,
        meeting_title: str,
    ) -> RunningBrief:
        self._ensure_key()
        schema = EXTRACTION_SCHEMA["properties"]["updated_group_brief"]
        prompt = (
            f"A user flagged an extraction error in meeting '{meeting_title}' ('This is wrong').\n"
            f"Item type: {corrected_item_type}\n"
            f"Wrong text: {original_text}\n"
            f"User correction: {corrected_text}\n\n"
            f"Current group running brief:\n{current_brief.model_dump_json(indent=2)}\n\n"
            "Update the running brief cleanly so the wrong item is replaced/removed and the correction is reflected. "
            "Keep the brief compact and factual."
        )
        raw, _, _ = await self._call_gemini_with_retry(prompt, schema=schema, response_mime_type="application/json")
        data = json.loads(raw)
        data["group_id"] = group_id
        data["group_name"] = group_name
        data["updated_at"] = datetime.now(timezone.utc).isoformat()
        return RunningBrief.model_validate(data)

    async def answer_ask_question(
        self,
        question: str,
        group_brief: Optional[RunningBrief],
        meetings: List[AskMeetingContext],
    ) -> AskResponse:
        self._ensure_key()
        schema = {
            "type": "object",
            "properties": {
                "answer": {"type": "string"},
                "citations": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {
                            "meeting_id": {"type": "string"},
                            "meeting_title": {"type": "string"},
                            "evidence": {"type": "string"},
                            "time_ms": {"type": "integer"},
                        },
                        "required": ["meeting_id", "meeting_title", "evidence", "time_ms"],
                    },
                },
            },
            "required": ["answer", "citations"],
        }
        brief_ctx = group_brief.model_dump_json(indent=2) if group_brief else "None"
        meetings_ctx = json.dumps([m.model_dump() for m in meetings], ensure_ascii=False)
        prompt = (
            "Answer the user's question ONLY using the provided meeting memory and running brief. "
            "If the answer is not in the meetings, say so honestly. "
            "Include exact citations referencing meeting_id, meeting_title, short evidence quote, and time_ms.\n\n"
            f"Running Brief:\n{brief_ctx}\n\n"
            f"Meetings:\n{meetings_ctx}\n\n"
            f"Question: {question}"
        )
        raw, in_tok, out_tok = await self._call_gemini_with_retry(
            prompt, schema=schema, response_mime_type="application/json"
        )
        data = json.loads(raw)
        valid_ids = {m.meeting_id: m.meeting_title for m in meetings}
        citations = [
            AskCitation(
                meeting_id=c["meeting_id"],
                meeting_title=valid_ids.get(c["meeting_id"], c["meeting_title"]),
                evidence=c["evidence"],
                time_ms=max(0, int(c.get("time_ms", 0))),
            )
            for c in data.get("citations", [])
            if c.get("meeting_id") in valid_ids
        ]
        return AskResponse(
            answer=str(data.get("answer", "")),
            citations=citations,
            model_name=self.model,
            input_tokens=in_tok,
            output_tokens=out_tok,
        )

    async def _call_gemini_with_retry(
        self,
        prompt: str,
        schema: Optional[dict] = None,
        response_mime_type: str = "application/json",
    ) -> Tuple[str, int, int]:
        generation_config: Dict[str, Any] = {"temperature": 0.15}
        if response_mime_type == "application/json":
            generation_config["response_mime_type"] = "application/json"
            if schema:
                generation_config["response_schema"] = schema

        payload = {
            "contents": [{"parts": [{"text": prompt}]}],
            "generationConfig": generation_config,
        }

        last_err = "Gemini request error"
        async with httpx.AsyncClient(timeout=90.0) as client:
            for attempt in range(3):
                try:
                    resp = await client.post(
                        self.base_url,
                        headers={
                            "Content-Type": "application/json",
                            "x-goog-api-key": self.api_key,
                        },
                        json=payload,
                    )
                    if resp.status_code == 200:
                        data = resp.json()
                        candidates = data.get("candidates", [])
                        if not candidates:
                            raise RuntimeError("No candidate returned by Gemini.")
                        text = candidates[0]["content"]["parts"][0]["text"].strip()
                        usage = data.get("usageMetadata", {})
                        return (
                            text,
                            int(usage.get("promptTokenCount", 0)),
                            int(usage.get("candidatesTokenCount", 0)),
                        )

                    last_err = f"Gemini HTTP {resp.status_code}"
                    if resp.status_code in (429, 500, 502, 503, 504) and attempt < 2:
                        await asyncio.sleep(1.0 * (2**attempt))
                        continue
                    raise RuntimeError(f"{last_err}: {resp.text[:200]}")
                except httpx.RequestError as exc:
                    last_err = f"Gemini network error: {type(exc).__name__}"
                    if attempt < 2:
                        await asyncio.sleep(1.0 * (2**attempt))
                        continue
                    raise RuntimeError(last_err) from exc

        raise RuntimeError(last_err)
