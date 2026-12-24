from abc import ABC, abstractmethod
from pathlib import Path
from backend.app.core.schemas import TranscriptionResult


class BaseSTTAdapter(ABC):
    @abstractmethod
    async def transcribe(
        self,
        audio_path: Path,
        speaker_labelling: bool = False,
        participant_count: int = 2,
    ) -> TranscriptionResult:
        """Transcribe an audio file into verbatim English/Hindi/Hinglish segments."""
        pass
