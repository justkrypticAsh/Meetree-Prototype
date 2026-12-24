import asyncio
import logging
from typing import List
import httpx

from backend.app.adapters.embeddings.base import BaseEmbeddingAdapter
from backend.app.core.config import settings

logger = logging.getLogger(__name__)


class GeminiEmbeddingAdapter(BaseEmbeddingAdapter):
    """Calls the configured Gemini embedding model. Fails loudly on any error."""

    def __init__(self, api_key: str | None = None, model: str | None = None):
        self.api_key = api_key or settings.GEMINI_API_KEY
        self.model = (model or settings.GEMINI_EMBEDDING_MODEL).strip()
        self.base_url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:embedContent"

    async def embed_text(self, text: str) -> List[float]:
        results = await self.embed_batch([text])
        return results[0]

    async def embed_batch(self, texts: List[str]) -> List[List[float]]:
        if not settings.is_gemini_configured() and not (
            self.api_key and self.api_key not in ("your_new_gemini_api_key_here", "REPLACE_WITH_NEW_GEMINI_API_KEY")
        ):
            raise RuntimeError("GEMINI_API_KEY is not configured on backend.")

        results: List[List[float]] = []
        async with httpx.AsyncClient(timeout=30.0) as client:
            for text in texts:
                vec = await self._embed_single_with_retry(client, text)
                results.append(vec)
        return results

    async def _embed_single_with_retry(self, client: httpx.AsyncClient, text: str) -> List[float]:
        payload = {
            "model": f"models/{self.model}",
            "content": {"parts": [{"text": text}]},
        }
        last_error: str = "Unknown embedding error"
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
                    values = data.get("embedding", {}).get("values", [])
                    if not values:
                        raise RuntimeError("Gemini embedding returned empty vector.")
                    return [float(v) for v in values]

                last_error = f"Gemini embedding HTTP {resp.status_code}"
                if resp.status_code in (429, 500, 502, 503, 504) and attempt < 2:
                    await asyncio.sleep(0.8 * (2**attempt))
                    continue
                raise RuntimeError(f"{last_error}: {resp.text[:200]}")
            except httpx.RequestError as exc:
                last_error = f"Embedding network error: {type(exc).__name__}"
                if attempt < 2:
                    await asyncio.sleep(0.8 * (2**attempt))
                    continue
                raise RuntimeError(last_error) from exc

        raise RuntimeError(last_error)
