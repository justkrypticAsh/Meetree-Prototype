# EASE: Project Discussion Memory Assistant

EASE is an intelligent discussion memory assistant prototype for iOS and macOS. It records in-person project meetings with verified participant consent, performs speaker diarization, extracts structured memory (decisions, claims, prerequisites, open questions) with exact audio timestamps, links claims across multiple meetings within the same project (confirms, contradicts, updates, resolves prerequisites), and generates 60–90 second spoken pre-meeting briefs via text-to-speech.

---

## Architecture & Tech Stack

- **iOS Client**: SwiftUI, iOS 17+, SwiftData for persistent storage, AVFoundation for audio recording & snippet playback, AVSpeechSynthesizer for spoken consent and audio briefs, WatchConnectivity for Phase 4 remote control.
- **Backend**: Python 3.11+ + FastAPI + SQLite (with normalized embeddings and vector cosine similarity).
- **Speech-to-Text & Diarization**: Pluggable adapter interface (default: **AssemblyAI**, swappable with **Deepgram**), with support for mixed English + Hindi / Hinglish speech. Includes offline/mock mode for local testing.
- **LLM Structured Analysis**: Pluggable adapter interface (default: **Google Gemini**, swappable with **Anthropic Claude**), producing strict JSON schemas with single-retry validation.
- **UI Design**: Modern iOS layout featuring:
  - **Screen 1 (Dashboard)**: Kylee Danford greeting, "AI Meeting Assistant" hero card with glowing blue mic button, active project selector, Pre-Meeting Audio Brief button, stacked meeting cards ("Today"), and a floating dock bar.
  - **Screen 2 (Recording)**: Animated audio waveform visualizer responding to mic input, central glowing soundwave orb, recording timer pill (`• 00:48`), dark Stop / Pause / Bookmark controls, and "✨ Detecting speakers" status pill.
  - **Screen 3 (AI Summary Report)**: Clean pill cards for Discussion, Decisions (with audio jump timestamp), Claims & Postulates (with memory badges: `[Contradicts]`, `[Updates]`, `[Confirms]`, `[Needs Review]`), Action Items (with interactive status toggle), Key Takeaways, Open Questions, Speaker Renaming, and Privacy Delete.

---

## Directory Structure

```text
Ease_0/
├── backend/
│   ├── app/
│   │   ├── adapters/
│   │   │   ├── stt/                 # BaseSTTAdapter, AssemblyAIAdapter, DeepgramAdapter
│   │   │   ├── llm/                 # BaseLLMAdapter, GeminiAdapter, ClaudeAdapter
│   │   │   └── embeddings/          # BaseEmbeddingAdapter, GeminiEmbeddingAdapter
│   │   ├── api/
│   │   │   └── routes.py            # POST /meetings, GET /projects/{id}/brief, etc.
│   │   ├── core/
│   │   │   ├── config.py            # .env settings
│   │   │   ├── database.py          # SQLite schema & foreign keys
│   │   │   └── schemas.py           # Pydantic schemas (decisions, claims, links, briefs)
│   │   ├── services/
│   │   │   ├── transcription.py     # Diarization service
│   │   │   ├── analysis.py          # Strict JSON LLM analysis & retry
│   │   │   ├── memory.py            # Cross-meeting link classifier (CONFIRMS/CONTRADICTS)
│   │   │   └── brief.py             # 60-90s spoken brief synthesizer
│   │   └── main.py                  # FastAPI application entrypoint
│   ├── tests/
│   │   ├── test_pipeline.py         # Schema validation & retry tests
│   │   └── test_memory_linking.py   # Multi-meeting memory linking & contradiction tests
│   ├── run_sample.py                # Standalone CLI test runner
│   ├── requirements.txt
│   ├── .env.example
│   └── .env
├── Ease_0/                          # iOS Client (SwiftUI)
│   ├── Models.swift                 # SwiftData @Models & Network DTOs
│   ├── Services.swift               # AudioRecorderService, AudioPlayerService, SpeechBriefService, BackendClient, WatchConnectivityManager
│   ├── Theme.swift                  # Color palette, card styling & gradients
│   ├── UIComponents.swift           # WaveformVisualizerView, FloatingDockBar, PillCardRow, AudioSnippetPlayerBar
│   ├── ConsentView.swift            # Pre-recording consent checkbox + AVSpeech announcement + audit log
│   ├── RecordingView.swift          # Live recording screen with animated waveform & controls
│   ├── ReportView.swift             # AI Summary screen with pill cards, claim badges & timestamp audio jump
│   ├── DashboardView.swift          # Main home screen with hero card, project selector & meeting stack
│   ├── WatchRemoteView.swift        # Apple Watch companion remote interface
│   ├── MyApp.swift                  # SwiftUI App lifecycle & SwiftData ModelContainer
│   └── ContentView.swift            # Root view
├── run_sample.py                    # Root CLI shortcut
└── README.md
```

---

## Quickstart Guide

### 1. Backend Setup & Run

1. Navigate to the backend directory and activate the virtual environment:
   ```bash
   cd backend
   source .venv/bin/activate
   ```
2. Configure API keys in `.env` (optional; if left blank, realistic mock mode runs automatically):
   ```bash
   cp .env.example .env
   # Edit .env to add ASSEMBLYAI_API_KEY, GEMINI_API_KEY, etc.
   ```
3. Start the FastAPI backend server:
   ```bash
   uvicorn backend.app.main:app --host 0.0.0.0 --port 8000 --reload
   ```

### 2. Run CLI Pipeline (Phase 1 & Phase 2 Test)

Run the standalone CLI test runner on any audio file:
```bash
backend/.venv/bin/python run_sample.py sample.m4a --domain Startup --project-name "Alpha Platform"
```
This will:
- Transcribe audio with speaker diarization.
- Run structured LLM analysis returning strict JSON schema.
- Perform cross-meeting memory linking against past meetings of the same project.
- Generate and print a 60–90 second spoken pre-meeting brief.

### 3. Run Automated Tests

Execute the unit and multi-meeting integration tests:
```bash
PYTHONPATH=. backend/.venv/bin/pytest backend/tests -v
```

### 4. Run iOS App

Open `Ease_0.xcodeproj` in Xcode (or compile via command line):
```bash
xcodebuild -scheme Ease_0 -destination "generic/platform=iOS Simulator" -configuration Debug build
```
In Xcode or Simulator:
1. Tap the glowing blue microphone button on the **AI Meeting Assistant** hero card.
2. Complete the **Explicit Consent** flow (checkbox + spoken announcement).
3. The app records with live waveform visualizer, background audio support, and interruption handling.
4. Tap **Stop** to upload to the backend and view the **AI Summary Report**.
5. Tap any decision or claim timestamp (e.g. `[00:22]`) to jump and listen to that audio snippet!
6. Tap **Pre-Meeting Audio Brief** to hear the synthesized audio brief for the upcoming meeting.

### 5. Phase 4: Apple Watch Remote

- The iOS app includes `WatchConnectivityManager` and `WatchRemoteCompanionView`.
- The watch companion allows starting and stopping recording remotely.
- **Safety Guard**: The Watch *never* records audio directly, and recording cannot be started from the watch until the explicit consent agreement is verified on the iPhone.
