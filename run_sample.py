#!/usr/bin/env python3
import argparse
import asyncio
import sys
from pathlib import Path

current_dir = Path(__file__).resolve().parent
if str(current_dir) not in sys.path:
    sys.path.insert(0, str(current_dir))

from backend.app.adapters.llm import get_llm_adapter
from backend.app.adapters.stt import get_stt_adapter
from backend.app.core.config import settings


async def main() -> None:
    parser = argparse.ArgumentParser(description="EASE Meeting Pipeline CLI Smoke Runner")
    parser.add_argument("audio_path", nargs="?", default="sample.m4a", help="Path to audio file (.m4a, .wav, .mp3)")
    parser.add_argument("--domain", default="General", help="Meeting domain")
    parser.add_argument("--title", default=None, help="Optional meeting title")
    args = parser.parse_args()

    audio_file = Path(args.audio_path)
    if not audio_file.exists():
        print(f"[!] Audio file not found: {audio_file}", file=sys.stderr)
        sys.exit(1)

    print(f"[*] Audio File : {audio_file.resolve()}")
    print(f"[*] Model      : {settings.GEMINI_MODEL}")

    stt = get_stt_adapter()
    transcription = await stt.transcribe(audio_file, speaker_labelling=False, participant_count=2)
    print(f"[*] Segments   : {len(transcription.segments)} ({transcription.latency_ms}ms)")

    llm = get_llm_adapter()
    extraction, ext_metrics, errors = await llm.extract_meeting_mom(
        segments=transcription.segments,
        meeting_title=args.title,
        domain=args.domain,
    )
    print(f"[*] Title      : {extraction.title}")
    print(f"[*] Summary    : {extraction.summary}")
    print(f"[*] Decisions  : {len(extraction.decisions)}")
    print(f"[*] Questions  : {len(extraction.open_questions)}")
    print(f"[*] ActionItems: {len(extraction.action_items)}")
    print(f"[*] Tokens     : in={transcription.input_tokens + ext_metrics.input_tokens}, out={transcription.output_tokens + ext_metrics.output_tokens}")
    if errors:
        print(f"[!] Validation retries: {errors}")


if __name__ == "__main__":
    asyncio.run(main())
