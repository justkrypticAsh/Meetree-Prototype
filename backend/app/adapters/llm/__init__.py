from typing import Optional
from backend.app.adapters.llm.base import BaseLLMAdapter
from backend.app.adapters.llm.gemini_adapter import GeminiAdapter


def get_llm_adapter(model: Optional[str] = None) -> BaseLLMAdapter:
    return GeminiAdapter(model=model)
