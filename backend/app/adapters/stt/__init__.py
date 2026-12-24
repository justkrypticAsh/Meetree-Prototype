from backend.app.adapters.stt.base import BaseSTTAdapter
from backend.app.adapters.stt.gemini_stt_adapter import GeminiSTTAdapter


def get_stt_adapter(model: str | None = None) -> BaseSTTAdapter:
    return GeminiSTTAdapter(model=model)
