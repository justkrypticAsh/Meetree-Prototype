from abc import ABC, abstractmethod
from typing import List, Optional, Tuple
from backend.app.core.schemas import (
    AskMeetingContext,
    AskResponse,
    GroupLinkSuggestionResponse,
    GroupSummaryCandidate,
    MeetingExtractionPayload,
    RunningBrief,
    StageMetrics,
    TranscriptSegment,
)


class BaseLLMAdapter(ABC):
    @abstractmethod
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
        pass

    @abstractmethod
    async def suggest_group_link(
        self,
        meeting_title: str,
        meeting_summary: str,
        candidates: List[GroupSummaryCandidate],
    ) -> GroupLinkSuggestionResponse:
        pass

    @abstractmethod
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
        pass

    @abstractmethod
    async def answer_ask_question(
        self,
        question: str,
        group_brief: Optional[RunningBrief],
        meetings: List[AskMeetingContext],
    ) -> AskResponse:
        pass
