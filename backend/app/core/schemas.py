from typing import List, Optional, Literal
from pydantic import BaseModel, Field

# ---------------------------------------------------------
# Transcription & Diarization Schemas
# ---------------------------------------------------------
TranscriptionEngine = Literal["gemini", "apple_speech_analyzer"]


class TranscriptSegment(BaseModel):
    speaker_label: str = Field(default="Speaker 1", description="Speaker 1..N when diarization is on")
    start_ms: int = Field(..., ge=0)
    end_ms: int = Field(..., ge=0)
    text: str


class TranscriptionResult(BaseModel):
    duration_ms: int = Field(..., ge=0)
    language: str = "en/hi"
    segments: List[TranscriptSegment] = Field(default_factory=list)
    full_text: str = ""
    engine_used: TranscriptionEngine = "gemini"
    input_tokens: int = 0
    output_tokens: int = 0
    latency_ms: int = 0
    model_name: str = ""


# ---------------------------------------------------------
# Running Brief (Per-Group Compact Memory State)
# ---------------------------------------------------------
class RunningBrief(BaseModel):
    group_id: str
    group_name: str
    summary: str = ""
    decisions: List[str] = Field(default_factory=list)
    open_questions: List[str] = Field(default_factory=list)
    commitments: List[str] = Field(default_factory=list)
    key_names: List[str] = Field(default_factory=list)
    updated_at: str = ""


# ---------------------------------------------------------
# Strict Extraction Schemas (Single-Request Meeting MoM)
# ---------------------------------------------------------
ActionItemStatus = Literal["open", "done", "not_relevant"]
ConnectionType = Literal["CONFIRMS", "CONTRADICTS", "UPDATES"]


class DecisionItem(BaseModel):
    text: str
    evidence: str = Field(..., description="Short verbatim quote from transcript")
    time_ms: int = Field(..., ge=0, description="Approximate start time in milliseconds")
    uncertain: bool = False


class OpenQuestionItem(BaseModel):
    text: str
    evidence: str = Field(..., description="Short verbatim quote from transcript")
    time_ms: int = Field(..., ge=0)
    uncertain: bool = False


class DependencyItem(BaseModel):
    waiting_person: str
    blocking_person: str
    description: str
    evidence: str
    time_ms: int = Field(..., ge=0)
    uncertain: bool = False


class ActionItemExtracted(BaseModel):
    text: str
    evidence: str = Field(..., description="Short verbatim quote supporting the action item")
    time_ms: int = Field(..., ge=0)
    status: ActionItemStatus = "open"
    uncertain: bool = False


class ConnectionItem(BaseModel):
    type: ConnectionType
    with_meeting_id: str
    note: str
    evidence: str
    time_ms: int = Field(..., ge=0)


class MeetingExtractionPayload(BaseModel):
    title: str
    summary: str = Field(..., description="3 to 5 lines summary")
    key_points: List[str] = Field(default_factory=list)
    decisions: List[DecisionItem] = Field(default_factory=list)
    open_questions: List[OpenQuestionItem] = Field(default_factory=list)
    dependencies: List[DependencyItem] = Field(default_factory=list)
    action_items: List[ActionItemExtracted] = Field(default_factory=list)
    connections: List[ConnectionItem] = Field(default_factory=list)
    updated_group_brief: Optional[RunningBrief] = None
    suggested_group_name: Optional[str] = None
    suggested_meeting_name: Optional[str] = None
    brief_60_90s: str = Field(..., description="Spoken-style 60 to 90 second brief")


# ---------------------------------------------------------
# Eval Metrics & Job Lifecycle Schemas
# ---------------------------------------------------------
class StageMetrics(BaseModel):
    stage: str
    model_name: str
    input_tokens: int = 0
    output_tokens: int = 0
    latency_ms: int = 0
    estimated_cost_usd: float = 0.0


class EvalRunMetrics(BaseModel):
    job_id: str
    transcription_engine: str
    model_name: str
    stt_latency_ms: int = 0
    extraction_latency_ms: int = 0
    total_latency_ms: int = 0
    input_tokens: int = 0
    output_tokens: int = 0
    estimated_cost_usd: float = 0.0
    validation_errors: List[str] = Field(default_factory=list)
    stages: List[StageMetrics] = Field(default_factory=list)


class MeetingJobResult(BaseModel):
    job_id: str
    transcription: TranscriptionResult
    extraction: MeetingExtractionPayload
    metrics: EvalRunMetrics


JobStatus = Literal["queued", "transcribing", "extracting", "completed", "failed"]


class JobCreatedResponse(BaseModel):
    job_id: str
    status: JobStatus
    expires_at: str


class JobStatusResponse(BaseModel):
    job_id: str
    status: JobStatus
    stage_message: str = ""
    result: Optional[MeetingJobResult] = None
    error_code: Optional[str] = None
    error_message: Optional[str] = None
    created_at: str
    updated_at: str
    expires_at: str


class JobAckResponse(BaseModel):
    job_id: str
    deleted: bool


# ---------------------------------------------------------
# Device Registration, Link Suggestion, Embeddings, Ask, Shares
# ---------------------------------------------------------
class DeviceRegisterRequest(BaseModel):
    device_id: Optional[str] = None
    attestation_mode: str = "keychain_hmac"
    push_token: Optional[str] = None


class DeviceRegisterResponse(BaseModel):
    device_id: str
    device_token: str
    attestation_mode: str


class GroupSummaryCandidate(BaseModel):
    group_id: str
    title: str
    short_summary: str


class GroupLinkSuggestionRequest(BaseModel):
    meeting_title: str
    meeting_summary: str
    candidate_groups: List[GroupSummaryCandidate] = Field(default_factory=list)


class GroupLinkSuggestionResponse(BaseModel):
    suggested_group_id: Optional[str] = None
    reason: str


class BriefRevisionRequest(BaseModel):
    group_id: str
    group_name: str
    current_brief: RunningBrief
    corrected_item_type: str
    original_text: str
    corrected_text: str
    meeting_title: str


class EmbeddingRequest(BaseModel):
    texts: List[str] = Field(..., min_length=1, max_length=64)


class EmbeddingResponse(BaseModel):
    model_name: str
    embeddings: List[List[float]]


class AskMeetingContext(BaseModel):
    meeting_id: str
    meeting_title: str
    created_at: str
    summary: str
    key_points: List[str] = Field(default_factory=list)
    decisions: List[DecisionItem] = Field(default_factory=list)
    open_questions: List[OpenQuestionItem] = Field(default_factory=list)
    action_items: List[ActionItemExtracted] = Field(default_factory=list)


class AskRequest(BaseModel):
    question: str = Field(..., min_length=1, max_length=2000)
    group_brief: Optional[RunningBrief] = None
    meetings: List[AskMeetingContext] = Field(default_factory=list)


class AskCitation(BaseModel):
    meeting_id: str
    meeting_title: str
    evidence: str
    time_ms: int = 0


class AskResponse(BaseModel):
    answer: str
    citations: List[AskCitation] = Field(default_factory=list)
    model_name: str = ""
    input_tokens: int = 0
    output_tokens: int = 0


ShareExpiryChoice = Literal["24h", "7d", "30d"]


class ShareCreateRequest(BaseModel):
    ciphertext_b64: str = Field(..., min_length=16)
    nonce_b64: str = Field(..., min_length=12)
    expires_in: ShareExpiryChoice = "7d"
    as_of: str


class ShareCreateResponse(BaseModel):
    token: str
    share_path: str
    expires_at: str
    as_of: str


class ShareBlobResponse(BaseModel):
    ciphertext_b64: str
    nonce_b64: str
    as_of: str
    expires_at: str
