import json
import pytest

from backend.app.adapters.embeddings.gemini_embedding_adapter import GeminiEmbeddingAdapter
from backend.app.adapters.llm.gemini_adapter import GeminiAdapter
from backend.app.core.config import settings
from backend.app.core.schemas import (
    GroupSummaryCandidate,
    RunningBrief,
    TranscriptSegment,
)


def _valid_extraction_dict(linked: bool = True) -> dict:
    return {
        "title": "Q4 Launch Sync",
        "summary": "Hinglish launch timeline discuss hui.\nFriday tak beta build release hoga.\nRohan API keys rotate karega.",
        "key_points": [
            "Beta build Friday tak ready hoga",
            "Hindi/Hinglish STT Gemini se chalega",
        ],
        "decisions": [
            {
                "text": "Beta Friday ko ship karenge",
                "evidence": "Chalo Friday ko hi beta ship kar dete hain",
                "time_ms": 12000,
                "uncertain": False,
            }
        ],
        "open_questions": [
            {
                "text": "Pricing tier India ke liye kya rakhen?",
                "evidence": "India pricing abhi final nahi hui hai",
                "time_ms": 45000,
                "uncertain": False,
            }
        ],
        "dependencies": [],
        "action_items": [
            {
                "text": "Rotate backend Gemini key",
                "evidence": "Main aaj shaam tak new Gemini key daal dunga",
                "time_ms": 62000,
                "status": "open",
                "uncertain": False,
            }
        ],
        "connections": (
            [
                {
                    "type": "UPDATES",
                    "with_meeting_id": "mtg_prev_1",
                    "note": "Launch date Wednesday se Friday shift hui",
                    "evidence": "Wednesday nahi ab Friday ko ship hoga",
                    "time_ms": 12000,
                }
            ]
            if linked
            else []
        ),
        "updated_group_brief": (
            {
                "group_id": "grp_1",
                "group_name": "Launch Sprint",
                "summary": "Friday beta ship final hua; India pricing open question hai.",
                "decisions": ["Beta Friday ko ship karenge"],
                "open_questions": ["Pricing tier India ke liye kya rakhen?"],
                "commitments": ["Rotate backend Gemini key"],
                "key_names": ["Rohan", "Ananya"],
                "updated_at": "",
            }
            if linked
            else None
        ),
        "suggested_group_name": "Launch Sprint" if not linked else None,
        "suggested_meeting_name": "Q4 Launch Sync",
        "brief_60_90s": "Pichhli meeting mein humne launch timeline dekha tha. Aaj decide hua ki beta build Friday ko ship hoga aur API key aaj rotate hogi.",
    }


@pytest.mark.asyncio
async def test_extraction_schema_validation_retries_once_and_succeeds():
    adapter = GeminiAdapter(api_key="fake-key", model="gemini-3.5-flash-lite")
    calls = {"count": 0}

    async def fake_call(prompt: str, schema=None, response_mime_type="application/json"):
        calls["count"] += 1
        if calls["count"] == 1:
            return "{not valid json", 100, 10
        return json.dumps(_valid_extraction_dict(linked=False)), 120, 95

    adapter._call_gemini_with_retry = fake_call  # type: ignore[method-assign]

    segments = [
        TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=15000, text="Chalo Friday ko hi beta ship kar dete hain")
    ]
    payload, metrics, validation_errors = await adapter.extract_meeting_mom(
        segments=segments,
        meeting_title="",
        domain="Product",
        group_running_brief=None,
        previous_meeting_id=None,
        previous_meeting_summary=None,
        notes_context="",
        ocr_context="",
    )

    assert calls["count"] == 2
    assert len(validation_errors) == 1
    assert payload.title == "Q4 Launch Sync"
    assert payload.connections == []
    assert payload.updated_group_brief is None
    assert metrics.input_tokens == 220
    assert metrics.output_tokens == 105


@pytest.mark.asyncio
async def test_extraction_schema_validation_fails_after_second_invalid_output():
    adapter = GeminiAdapter(api_key="fake-key", model="gemini-3.5-flash-lite")

    async def always_bad(prompt: str, schema=None, response_mime_type="application/json"):
        return json.dumps({"title": "Incomplete only"}), 50, 5

    adapter._call_gemini_with_retry = always_bad  # type: ignore[method-assign]

    segments = [TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=5000, text="Test")]
    with pytest.raises(RuntimeError, match="schema validation"):
        await adapter.extract_meeting_mom(
            segments=segments,
            meeting_title="Test",
            domain="",
            group_running_brief=None,
            previous_meeting_id=None,
            previous_meeting_summary=None,
            notes_context="",
            ocr_context="",
        )


@pytest.mark.asyncio
async def test_linked_meeting_updates_running_brief_and_preserves_group_id():
    adapter = GeminiAdapter(api_key="fake-key", model="gemini-3.5-flash-lite")

    async def linked_ok(prompt: str, schema=None, response_mime_type="application/json"):
        data = _valid_extraction_dict(linked=True)
        # Simulate LLM returning wrong/blank group_id to verify server normalization
        data["updated_group_brief"]["group_id"] = "wrong_id"
        return json.dumps(data), 180, 140

    adapter._call_gemini_with_retry = linked_ok  # type: ignore[method-assign]

    existing_brief = RunningBrief(
        group_id="grp_real_42",
        group_name="Launch Sprint",
        summary="Prior launch prep.",
        decisions=["Use Gemini STT"],
        open_questions=["Ship date?"],
        commitments=[],
        key_names=["Rohan"],
        updated_at="2026-12-10T10:00:00Z",
    )
    segments = [
        TranscriptSegment(speaker_label="Speaker 1", start_ms=0, end_ms=13000, text="Wednesday nahi ab Friday ko ship hoga")
    ]

    payload, _, _ = await adapter.extract_meeting_mom(
        segments=segments,
        meeting_title="Q4 Launch Sync",
        domain="Engineering",
        group_running_brief=existing_brief,
        previous_meeting_id="mtg_prev_1",
        previous_meeting_summary="Target was Wednesday",
        notes_context="",
        ocr_context="",
    )

    assert len(payload.connections) == 1
    assert payload.connections[0].type == "UPDATES"
    assert payload.connections[0].with_meeting_id == "mtg_prev_1"
    assert payload.updated_group_brief is not None
    assert payload.updated_group_brief.group_id == "grp_real_42"
    assert "Friday" in payload.updated_group_brief.decisions[0]


@pytest.mark.asyncio
async def test_suggest_group_link_validates_candidate_ids():
    adapter = GeminiAdapter(api_key="fake-key", model="gemini-3.5-flash-lite")

    async def bad_candidate(prompt: str, schema=None, response_mime_type="application/json"):
        return json.dumps({"suggested_group_id": "non_existent_id", "reason": "Guess"}), 20, 10

    adapter._call_gemini_with_retry = bad_candidate  # type: ignore[method-assign]
    candidates = [GroupSummaryCandidate(group_id="grp_1", title="Sales Hiring", short_summary="Hiring Q4")]
    res = await adapter.suggest_group_link("Hiring Debrief", "Discussed AE candidates", candidates)
    assert res.suggested_group_id is None

    async def good_candidate(prompt: str, schema=None, response_mime_type="application/json"):
        return json.dumps({"suggested_group_id": "grp_1", "reason": "Continues AE hiring"}), 20, 10

    adapter._call_gemini_with_retry = good_candidate  # type: ignore[method-assign]
    res2 = await adapter.suggest_group_link("Hiring Debrief", "Discussed AE candidates", candidates)
    assert res2.suggested_group_id == "grp_1"
    assert "AE hiring" in res2.reason


@pytest.mark.asyncio
async def test_embedding_adapter_fails_loudly_without_hash_fallback(monkeypatch: pytest.MonkeyPatch):
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "REPLACE_WITH_NEW_GEMINI_API_KEY")
    adapter = GeminiEmbeddingAdapter(api_key="REPLACE_WITH_NEW_GEMINI_API_KEY")
    with pytest.raises(RuntimeError, match="GEMINI_API_KEY"):
        await adapter.embed_batch(["hello world"])
