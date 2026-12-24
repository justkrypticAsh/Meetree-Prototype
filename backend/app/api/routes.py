import json
from pathlib import Path
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, Request, UploadFile, status
from fastapi.responses import HTMLResponse

from backend.app.adapters.embeddings import get_embedding_adapter
from backend.app.adapters.llm import get_llm_adapter
from backend.app.core.config import settings
from backend.app.core.schemas import (
    AskRequest,
    AskResponse,
    BriefRevisionRequest,
    DeviceRegisterRequest,
    DeviceRegisterResponse,
    EmbeddingRequest,
    EmbeddingResponse,
    GroupLinkSuggestionRequest,
    GroupLinkSuggestionResponse,
    JobAckResponse,
    JobCreatedResponse,
    JobStatusResponse,
    RunningBrief,
    ShareBlobResponse,
    ShareCreateRequest,
    ShareCreateResponse,
)
from backend.app.core.security import check_rate_limit, register_or_rotate_device, verify_device_headers
from backend.app.services.job_queue import job_manager
from backend.app.services.share_service import render_encrypted_share_html, share_service

router = APIRouter()


@router.get("/health")
def health_check():
    return {
        "status": "healthy",
        "model": settings.GEMINI_MODEL,
        "allowed_models": settings.GEMINI_ALLOWED_MODELS,
        "embedding_model": settings.GEMINI_EMBEDDING_MODEL,
        "gemini_configured": settings.is_gemini_configured(),
    }


# ---------------------------------------------------------
# Device Registration (Per-install Keychain Token Auth)
# ---------------------------------------------------------
@router.post("/auth/register-device", response_model=DeviceRegisterResponse)
def register_device(req: DeviceRegisterRequest, request: Request):
    client_ip = request.client.host if request.client else "unknown"
    check_rate_limit(f"reg_{client_ip}", max_requests=30, window_seconds=60)
    dev_id, token = register_or_rotate_device(req.device_id, req.attestation_mode)
    return DeviceRegisterResponse(
        device_id=dev_id,
        device_token=token,
        attestation_mode=req.attestation_mode,
    )


# ---------------------------------------------------------
# Stateless Meeting Processing Jobs
# ---------------------------------------------------------
@router.post(
    "/jobs/meetings",
    response_model=JobCreatedResponse,
    status_code=status.HTTP_202_ACCEPTED,
)
async def submit_meeting_job(
    device_id: str = Depends(verify_device_headers),
    idempotency_key: Optional[str] = Header(default=None),
    audio: Optional[UploadFile] = File(default=None),
    transcript_segments_json: Optional[str] = Form(default=None),
    meeting_title: Optional[str] = Form(default=None),
    domain: str = Form(default="General"),
    duration_ms: int = Form(default=0),
    language: str = Form(default="en/hi"),
    transcription_engine: str = Form(default="gemini"),
    speaker_labelling: bool = Form(default=False),
    participant_count: int = Form(default=2),
    group_running_brief_json: Optional[str] = Form(default=None),
    previous_meeting_id: Optional[str] = Form(default=None),
    previous_meeting_summary: Optional[str] = Form(default=None),
    notes_context: Optional[str] = Form(default=None),
    ocr_context: Optional[str] = Form(default=None),
    model_override: Optional[str] = Form(default=None),
):
    if transcription_engine not in ("gemini", "apple_speech_analyzer"):
        raise HTTPException(status_code=400, detail="Unsupported transcription engine.")

    try:
        selected_model = settings.validate_model(model_override)
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    audio_bytes: Optional[bytes] = None
    audio_suffix = ".m4a"
    if audio is not None:
        audio_bytes = await audio.read()
        audio_suffix = Path(audio.filename or "meeting.m4a").suffix or ".m4a"
        if not audio_bytes:
            raise HTTPException(status_code=400, detail="Uploaded audio file is empty.")

    transcript_segments = None
    if transcript_segments_json:
        try:
            transcript_segments = json.loads(transcript_segments_json)
        except json.JSONDecodeError:
            raise HTTPException(status_code=400, detail="Invalid transcript_segments_json.")

    if audio_bytes is None and not transcript_segments:
        raise HTTPException(status_code=400, detail="Provide either audio file or transcript_segments_json.")

    group_brief = None
    if group_running_brief_json:
        try:
            group_brief = json.loads(group_running_brief_json)
        except json.JSONDecodeError:
            raise HTTPException(status_code=400, detail="Invalid group_running_brief_json.")

    payload_dict = {
        "meeting_title": meeting_title,
        "domain": domain,
        "duration_ms": duration_ms,
        "language": language,
        "audio_suffix": audio_suffix,
        "transcript_segments": transcript_segments,
        "speaker_labelling": speaker_labelling,
        "participant_count": participant_count,
        "group_running_brief": group_brief,
        "previous_meeting_id": previous_meeting_id,
        "previous_meeting_summary": previous_meeting_summary,
        "notes_context": notes_context,
        "ocr_context": ocr_context,
    }

    return job_manager.enqueue_meeting_job(
        device_id=device_id,
        idempotency_key=idempotency_key,
        audio_bytes=audio_bytes,
        audio_suffix=audio_suffix,
        payload_dict=payload_dict,
        transcription_engine=transcription_engine,
        model_name=selected_model,
    )


@router.get("/jobs/{job_id}", response_model=JobStatusResponse)
def get_job_status(job_id: str, device_id: str = Depends(verify_device_headers)):
    res = job_manager.get_job_status(job_id, device_id)
    if not res:
        raise HTTPException(status_code=404, detail="Job not found or already deleted.")
    return res


@router.post("/jobs/{job_id}/ack", response_model=JobAckResponse)
def ack_job(job_id: str, device_id: str = Depends(verify_device_headers)):
    res = job_manager.ack_and_hard_delete(job_id, device_id)
    if not res.deleted:
        raise HTTPException(status_code=404, detail="Job not found or already deleted.")
    return res


# ---------------------------------------------------------
# Stateless AI Utilities: Link Suggestion, Brief Revision, Embeddings, Ask
# ---------------------------------------------------------
@router.post("/groups/suggest-link", response_model=GroupLinkSuggestionResponse)
async def suggest_group_link(
    req: GroupLinkSuggestionRequest,
    device_id: str = Depends(verify_device_headers),
):
    try:
        llm = get_llm_adapter()
        return await llm.suggest_group_link(
            meeting_title=req.meeting_title,
            meeting_summary=req.meeting_summary,
            candidates=req.candidate_groups,
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Group link suggestion failed: {exc}")


@router.post("/groups/revise-brief", response_model=RunningBrief)
async def revise_group_brief(
    req: BriefRevisionRequest,
    device_id: str = Depends(verify_device_headers),
):
    try:
        llm = get_llm_adapter()
        return await llm.revise_running_brief(
            group_id=req.group_id,
            group_name=req.group_name,
            current_brief=req.current_brief,
            corrected_item_type=req.corrected_item_type,
            original_text=req.original_text,
            corrected_text=req.corrected_text,
            meeting_title=req.meeting_title,
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Brief revision failed: {exc}")


@router.post("/embeddings", response_model=EmbeddingResponse)
async def create_embeddings(
    req: EmbeddingRequest,
    device_id: str = Depends(verify_device_headers),
):
    try:
        adapter = get_embedding_adapter()
        vectors = await adapter.embed_batch(req.texts)
        return EmbeddingResponse(
            model_name=settings.GEMINI_EMBEDDING_MODEL,
            embeddings=vectors,
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Embedding failed: {exc}")


@router.post("/ask", response_model=AskResponse)
async def ask_across_meetings(
    req: AskRequest,
    device_id: str = Depends(verify_device_headers),
):
    try:
        llm = get_llm_adapter()
        return await llm.answer_ask_question(
            question=req.question,
            group_brief=req.group_brief,
            meetings=req.meetings,
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Ask query failed: {exc}")


# ---------------------------------------------------------
# End-to-End Encrypted Read-Only Share Links
# ---------------------------------------------------------
@router.post("/shares", response_model=ShareCreateResponse, status_code=status.HTTP_201_CREATED)
def create_share(req: ShareCreateRequest, device_id: str = Depends(verify_device_headers)):
    return share_service.create_share(device_id, req)


@router.delete("/shares/{token}", status_code=status.HTTP_204_NO_CONTENT)
def revoke_share(token: str, device_id: str = Depends(verify_device_headers)):
    deleted = share_service.revoke_share(token, device_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="Share link not found.")


@router.get("/api/shares/{token}", response_model=ShareBlobResponse)
def fetch_share_blob(token: str, request: Request):
    client_ip = request.client.host if request.client else "unknown"
    check_rate_limit(f"share_read_{client_ip}", max_requests=60, window_seconds=60)
    blob = share_service.get_share_blob(token)
    if not blob:
        raise HTTPException(status_code=404, detail="Share link expired or revoked.")
    return blob


@router.get("/s/{token}", response_class=HTMLResponse)
def render_share_page(token: str, request: Request):
    client_ip = request.client.host if request.client else "unknown"
    check_rate_limit(f"share_page_{client_ip}", max_requests=60, window_seconds=60)
    blob = share_service.get_share_blob(token)
    if not blob:
        return HTMLResponse(
            content="""<!DOCTYPE html><html><body style="font-family:-apple-system,sans-serif;padding:40px;text-align:center;">
            <h2>Link Expired or Revoked</h2>
            <p>This shared meeting note is no longer available.</p>
            </body></html>""",
            status_code=404,
        )
    return HTMLResponse(content=render_encrypted_share_html(token))
