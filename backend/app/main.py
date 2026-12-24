import asyncio
import logging
from contextlib import asynccontextmanager
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from backend.app.api.routes import router
from backend.app.core.config import settings
from backend.app.core.database import init_db
from backend.app.core.logging_config import configure_logging
from backend.app.services.job_queue import job_manager
from backend.app.services.share_service import share_service

configure_logging(settings.LOG_LEVEL)
logger = logging.getLogger("ease")


async def _share_reaper_loop() -> None:
    while True:
        try:
            share_service.sweep_expired_shares()
            await asyncio.sleep(60.0)
        except asyncio.CancelledError:
            break
        except Exception:
            await asyncio.sleep(60.0)


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("Initializing Meetree stateless backend...")
    init_db()
    await job_manager.start()
    share_reaper = asyncio.create_task(_share_reaper_loop())
    logger.info("Meetree backend ready.")
    yield
    share_reaper.cancel()
    await job_manager.stop()
    logger.info("Meetree backend stopped.")


app = FastAPI(
    title="Meetree - Stateless Meeting Memory API",
    version="2.0.0",
    description="Stateless meeting processing, running-brief extraction, and E2EE read-only share blobs.",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["*"],
)

app.include_router(router)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("backend.app.main:app", host=settings.HOST, port=settings.PORT, reload=True)
