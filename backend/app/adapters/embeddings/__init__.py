from backend.app.adapters.embeddings.base import BaseEmbeddingAdapter
from backend.app.adapters.embeddings.gemini_embedding_adapter import GeminiEmbeddingAdapter


def get_embedding_adapter() -> BaseEmbeddingAdapter:
    return GeminiEmbeddingAdapter()
