from abc import ABC, abstractmethod
from typing import List

class BaseEmbeddingAdapter(ABC):
    @abstractmethod
    async def embed_text(self, text: str) -> List[float]:
        """Generate normalized vector embedding for given text."""
        pass

    @abstractmethod
    async def embed_batch(self, texts: List[str]) -> List[List[float]]:
        """Generate normalized vector embeddings for a list of texts."""
        pass
