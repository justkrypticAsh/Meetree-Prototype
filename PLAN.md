# EASE Upgrade Plan: Prototype → Production App

> **Status:** Awaiting approval before implementation begins.  
> **Scope:** Full upgrade of the existing SwiftUI iOS client (`Ease_0/`) and FastAPI backend (`backend/`) to match the finalized product, architecture, security, AI, Apple-integration, UI, and Eval specifications.

---

## 1. What Currently Exists (Codebase Audit)

### Backend (`backend/`)
- **Entry & Routes ([main.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/main.py), [routes.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/api/routes.py)):** Synchronous `POST /meetings` upload-and-process pipeline, `/projects/*` CRUD & context/brief/memory routes, `/dependencies/*`, `/tokens`, `/p/{token}` HTML progress portal, and `POST /p/{token}/update` write endpoint.
- **Database ([database.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/core/database.py), [demo_seed.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/core/demo_seed.py)):** Persistent SQLite (`ease.db`) storing `projects`, `meetings`, `transcripts`, `decisions`, `claims`, `prerequisites`, `dependencies`, `participant_tokens`, `activity_logs`, `links`, `speaker_mappings`, `consent_logs`, plus auto-seeded demo data on startup.
- **AI Adapters & Services:**
  - STT ([gemini_stt_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/stt/gemini_stt_adapter.py), [assemblyai_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/stt/assemblyai_adapter.py), [deepgram_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/stt/deepgram_adapter.py)): Gemini multimodal inline Base64 STT with 25s timeout and silent fallback transcript; AssemblyAI & Deepgram adapters.
  - LLM ([gemini_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/llm/gemini_adapter.py), [claude_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/llm/claude_adapter.py)): Structured extraction with 1 retry, brief generation, claim relation classifier, plus silent `_mock_analysis` / `_mock_brief` / `_mock_classify` fallbacks.
  - Embeddings ([gemini_embedding_adapter.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/adapters/embeddings/gemini_embedding_adapter.py)): Calls deprecated `text-embedding-004` (which 404s) and silently falls back to a 128-dim local hash embedding.
  - Services ([analysis.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/services/analysis.py), [memory.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/services/memory.py), [brief.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/services/brief.py), [workflow.py](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/backend/app/services/workflow.py)): All centered on `project_id`, server-stored meeting memory, and project-management task dependencies.
- **Tests (`backend/tests/`):** 15 pytest cases covering schemas, memory linking, workflow dependencies, and `/p/{token}` write flows.

### iOS Client (`Ease_0/`)
- **Project Config ([project.yml](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/project.yml)):** Targets `iOS 17.0`, `NSAllowsArbitraryLoads: YES`, single app target (`Ease_0`, no Live Activity Widget Extension or Watch target).
- **Models & State ([Models.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/Models.swift), [AppStateStore.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/AppStateStore.swift), [MyApp.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/MyApp.swift)):**
  - Hardcoded Gemini API key (`AppSettings.customApiKey`) and client-side model picker (`AppSettings.currentModel`) sent via `X-Gemini-Key` / `X-Gemini-Model` headers.
  - `SwiftData` models (`ProjectItem`, `MeetingItem`, etc.) exist in `MyApp.swift` without CloudKit sync, while most UI actually reads `AppStateStore` (`UserDefaults` defaultSpaces/defaultDiscussions) and `MockDataService`.
- **Services ([Services.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/Services.swift)):**
  - `AudioRecorderService` (`AVAudioRecorder`, basic interruption pause/resume, no crash recovery, no route-change/low-storage handling).
  - `AudioPlayerService` (`AVAudioPlayer`), `SpeechBriefService` (`AVSpeechSynthesizer`).
  - `BackendClient` with synchronous `URLSession.shared` uploads, silent `fallbackReport`, `MockDataService` fallbacks, and `sampleTokens`.
  - `WatchConnectivityManager` basic `START`/`STOP` handler.
- **UI (`Ease_0/*.swift`, `DesignSystem/`, `Legacy/`):**
  - 3-tab custom floating pill bar (`Dashboard`, `Library`, `Tasks`) + Search circle button; purple `#6B4FA0` accent; heavy use of "Space", "Project", and hardcoded demo cards in `DashboardView`, `ConversationsView`, `TasksView`, `MemberShareSheetView`, `SpaceDetailView`, `ReviewParticipantsView`, `UIDesignReviewDetailsView`, `DraftMoMReviewView`, `MeetingSummarySheetView`.
  - `Ease_0/Legacy/` contains 8 unused prototype files.

---

## 2. Keep vs. Rewrite Decisions

### Keep & Refactor
1. **`AudioPlayerService` & `SpeechBriefService` ([Services.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/Services.swift)):** Core AVAudioPlayer snippet jumping and AVSpeechSynthesizer playback work cleanly; extend with playback progress, rate/accessibility controls, and captions support.
2. **Design System Foundations ([EaseCard.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/DesignSystem/EaseCard.swift), `EaseHaptics.swift`, `StatusChip.swift`, `SectionLabel.swift`):** Good native HIG foundations; update accent to coral `#F0645A`, remove custom floating tab chrome, enforce 8pt grid & full Dynamic Type/Reduce Motion.
3. **Consent Flow Concept ([ConsentView.swift](file:///Users/ashishkumarsharma/Library/Mobile%20Documents/com~apple~CloudDocs/Team%208/Ease_0/Ease_0/ConsentView.swift)):** Replace mandatory spoken gate with the spec's one-line `"I've told the participants"` confirmation (remembered per session, logged locally, shown on first launch/first use).
4. **Backend FastAPI + Pydantic + Adapter Pattern:** Structure is clean; keep `FastAPI`, `Pydantic`, and `GeminiAdapter` core structure while rewriting storage/routes/jobs/security.
5. **Existing `WatchConnectivityManager` Skeleton:** Salvageable as base for v1.1 Watch remote start/stop with proper compatibility/background error handling.

### Rewrite / Replace
1. **Entity & Data Layer (Swift + Python):** Rename everything to `Meeting` and `Group` (`MeetingGroup`); eliminate all `project` and `space` identifiers, routes, DB tables, and UI copy. Move source of truth to on-device `SwiftData` (with CloudKit private DB sync + file-level Data Protection + audio excluded from iCloud backup) + local SQLite FTS5 / SwiftData search index.
2. **Backend Persistence & Job Queue:** Replace stateful `ease.db` meeting storage and synchronous `POST /meetings` with a **stateless job pipeline** (`POST /jobs/meetings` → `jobs` queue → worker → `GET /jobs/{id}` → `POST /jobs/{id}/ack` hard-delete + 24h TTL reaper), per-device auth + quotas, and content-free usage logging.
3. **Share Links (`POST /p/{token}/update` → E2EE `GET /s/{token}`):** Remove writable `/p/{token}/update` and server-side plaintext tasks. Implement on-device **AES-GCM (`CryptoKit`)** encryption where the key lives solely in `#key` URL fragment, server stores ciphertext only (`share_blobs`), 24h/7d/30d expiry + hard delete, and static WebCrypto in-browser decryption page.
4. **AI Pipeline:**
   - Replace `text-embedding-004` + silent hash fallback with env-configured `gemini-embedding-001` (fail loudly on error).
   - Remove hardcoded API keys & client model picker; enforce server-side model allowlist.
   - Support whole-meeting single-request extraction (chunk audio *only* when audio exceeds Gemini limits via Files API / audio splitting before merging transcript), updated schema (`action_items` with no owner UI field, `connections`, `updated_group_brief`, `brief_60_90s`, evidence quotes + approximate times), link suggestion, and Ask Q&A with citations.
   - Add debug-switchable `Apple SpeechAnalyzer` (`SpeechTranscriber` + runtime `supportedLocale` check + Gemini fallback) vs `Gemini Audio`.
   - Remove `_mock_analysis`, `_mock_brief`, `_mock_classify`, `fallbackReport`, `MockDataService` from all production paths (gate demo seed strictly behind `#if DEBUG` "Demo data" toggle).
5. **Recorder & Uploader:** Rewrite `AudioRecorderService` onto `AVAudioEngine` (progressive file write for app-kill partial recovery, route change, low storage, interruption handling) + `URLSession` background resumable upload.
6. **UI Navigation & Screens:** Replace 3-tab custom bar + template screens with native iOS 26 `TabView` (2 tabs: `Desk` and `Meetings`) + trailing Record button (`tabViewBottomAccessory` / Liquid Glass button), EventKit Calendar & Reminders, Live Activity (`ActivityKit`), App Intents, Notes/Attachments/OCR, PDF export, and `#if DEBUG` Eval harness. Delete `Ease_0/Legacy/` and obsolete sample-only views (`UIDesignReviewDetailsView`, `ReviewParticipantsView`, `DraftMoMReviewView`, `MeetingSummarySheetView`, `AllSpacesView`, `AllDiscussionsView`, `SpaceDetailView`, `NewSpaceSheetView`).

---

## 3. Risks & Mitigations

| Risk | Impact | Mitigation |
| :--- | :--- | :--- |
| **Xcode / OS SDK Version & iOS 26 APIs** | Machine has iOS 27.2 SDK & Simulators (`iOS 27.0` / `27.2`); deployment target `26.0` supports `SpeechAnalyzer`, `.tabViewBottomAccessory`, Liquid Glass. Simulator lacks physical mic hardware, `DeviceCheck`/`App Attest`, Face ID hardware enrollment (unless simulated), Live Activity hardware Dynamic Island, and real Apple Watch pairing. | Compile & run automated tests on Simulator; clearly test Simulator-supported paths and document physical-device/Watch/APNs items that cannot be fully verified without hardware. |
| **Missing External Security/Lint CLIs (`snyk`, `semgrep`, `pip-audit`, `swiftlint`)** | Spec requires lint + Snyk/Semgrep + dependency audit. Tools are currently absent from PATH. | Install `ruff`, `pip-audit`, `semgrep` (or `bandit`) in `backend/.venv` and `swiftlint` via Homebrew if accessible; if offline/blocked by environment, report exact tool status transparently and run Python/Swift static checks. |
| **CloudKit & APNs Entitlements** | CloudKit private DB sync and Silent Push (`aps-environment`) require valid Apple Developer provisioning & entitlements (`com.apple.developer.icloud-container-identifiers`, Push Notifications). | Configure entitlements cleanly in `project.yml`; ensure SwiftData gracefully operates locally if iCloud account isn't signed in on Simulator, and document provisioning requirements for physical testing. |
| **Long In-Person Meetings (>20 MB / >45 min audio)** | Gemini inline Base64 fails >20MB; client upload could time out on slow cellular networks. | Use `URLSession` background upload + backend Gemini Files API upload (`files.upload`) and chunk audio *only* when duration/size exceeds Gemini model limits, then combine verbatim transcript for single-request extraction. |
| **App Transport Security (ATS) vs Local Dev** | Production requires strict TLS (`NSAllowsArbitraryLoads = NO`), but local FastAPI dev runs on `http://127.0.0.1:8000`. | Set `NSAllowsArbitraryLoads: NO` globally; allow `NSAllowsLocalNetworking: YES` strictly via `Debug` build configuration (`INFOPLIST`) so Release builds enforce strict TLS. |
| **50+ Concurrent Jobs Load Test on SQLite** | SQLite write contention under 50+ concurrent job submissions can throw `database is locked`. | Enable SQLite `WAL` mode + `busy_timeout=10000`, async connection/queue worker pool (`asyncio.Queue` with bounded concurrency), and test 50+ concurrent `POST /jobs/meetings` calls explicitly. |

---

## 4. Phased Implementation Plan

### Phase A: Data Model + "Meeting" Rename + Stateless Backend Job Pipeline + Security
- **Rename:** Purge all `project` / `space` terminology across Swift, Python, SQLite, routes, and `Ease_0/Legacy/`. Introduce `Meeting`, `MeetingGroup`, `RunningBrief`, `ActionItem`, `Connection`, `Note`, `Attachment`, `ShareLinkRecord`, `EvalMetrics`.
- **iOS Local Store:** `SwiftData` schema with `CloudKit` private database configuration (graceful local fallback when unauthenticated), `FileProtectionType.completeUntilFirstUnlock` for store & audio directory, `isExcludedFromBackup = true` for audio files, optional Face ID/passcode lock (`LocalAuthentication`), Keychain-backed per-install device token (+ `DCAppAttestService` / `DCDevice` hook when available).
- **Backend Stateless Job Pipeline:**
  - `POST /auth/register-device` (install identity + signed token), per-device rate limiting & daily quota enforcement.
  - `POST /jobs/meetings` (idempotent via `Idempotency-Key`, stores ephemeral encrypted temp audio/transcript + phone-supplied `group_running_brief` + `previous_mom`, returns `202` `{job_id}`).
  - Async worker pool + job status `GET /jobs/{job_id}` + `POST /jobs/{job_id}/ack` (hard-deletes audio, input payload, and output JSON) + 24h TTL background reaper.
  - Content-free `usage_logs` table (tokens, latency per stage, model, estimated cost, error code — zero transcript/audio/names).
  - Scrubbed logging filter ensuring zero PII/content leaks in logs/errors.
  - Remove hardcoded API keys, remove client model picker / `X-Gemini-*` headers, enforce `GEMINI_ALLOWED_MODELS` allowlist in `.env`, pin all versions in `backend/requirements.txt`, update `.gitignore`.
- **Verify:** Build iOS + backend unit tests (job TTL hard deletion, ack hard deletion, device auth/quotas, idempotency) + lint + security scan + 50-concurrent-job load test.

### Phase B: Recording + Resumable Upload + Transcription + Extraction
- **Recording (`AVAudioEngine`):** Background audio mode, interruption handling (calls, Siri), route-change handling, low-storage preflight/monitoring, progressive file write for app-kill partial audio recovery on next launch.
- **Upload & Polling:** `URLSession` background-configured resumable upload with exponential backoff retry on `429`/`5xx`, honest processing screen polling `GET /jobs/{id}`, silent push handler + local `UserNotifications` when MoM is ready.
- **Transcription Switch (Debug):**
  - `(a)` Gemini audio transcription (default for Hindi/Hinglish; uses Files API + audio chunking only if exceeding limits).
  - `(b)` Apple `SpeechAnalyzer` (`SpeechTranscriber` + runtime `SpeechTranscriber.supportedLocale(equivalentTo:)` check, auto-fallback to Gemini if unsupported).
  - Persist `transcriptionEngineUsed` on every `Meeting`.
- **Extraction & Embeddings:**
  - Single-request whole-meeting extraction with strict JSON schema (title, 3–5 line summary, key points, decisions, open questions, dependencies, `action_items` with evidence + time + no owner UI, connections, `updated_group_brief`, `suggested_group_name`, `suggested_meeting_name`, `brief_60_90s`), server-side Pydantic validation + 1 retry.
  - Embeddings endpoint using `GEMINI_EMBEDDING_MODEL` (`gemini-embedding-001` from `.env`), failing loudly on errors (no hash fallback).
  - Speaker labelling toggle (default OFF; max speakers = `participants + 1`; `Speaker 1..N` only).
- **Verify:** Build + unit tests (schema validation, retry logic, consent gate, partial recovery, embedding error surfacing, SpeechAnalyzer locale check) + lint + security scan + 50-concurrent load test.

### Phase C: MoM, Linking, Groups, Running Brief, Action Items
- **Linking & Groups:** Phone manages `MeetingGroup` + bounded `RunningBrief`. Support Link / Unlink / Relink on any `Meeting`; AI link suggestion (`POST /groups/suggest-link` using titles + short summaries only) shown as a banner in MoM; `"This is wrong"` correction on any extracted item updates both the `Meeting` MoM and triggers/updates the group's `RunningBrief`.
- **MoM Screen:** Title, date, group chip + suggestion banner, Connections section at top (when linked), Summary, Key points, Decisions, Open questions, Dependencies, 60–90s Brief (read + `AVSpeechSynthesizer` accessible player), `"View Action Items"`, `"Mark as reviewed"` (Share disabled until reviewed).
- **Action Items Screen:** Simple meeting list, swipe `Done` / `Not relevant` (no owners), collapsed `"as mentioned"` evidence quote + timestamp, audio snippet jump (`AudioSnippetSheetView`).
- **Verify:** Build + unit tests (running-brief update, linking/unlinking/relinking, `"This is wrong"` update, review gate) + lint + security scan + backend load test.

### Phase D: Desk, Meetings Tab, Calendar, Search & Ask
- **Navigation Shell:** Native iOS 26 `TabView` (`Desk`, `Meetings`) + separate trailing HIG Record button (visible on top-level tabs; instant record respecting consent). First-launch consent explainer.
- **Desk Tab:** Top-right Calendar icon & Profile avatar. Sections: `Upcoming` (`EventKit`), `Needs review`, `Action items` (swipe `Done` / `Not relevant`, no owners), `What changed` (latest connections).
- **Calendar Screen (`EventKit`):** Day / Week / Month views listing real scheduled events + `+` to schedule (`name`, `date/time`, `participants` [name, phone, email, alias], `Linked / Not linked` + group, reminder) persisted as real `EKEvent` + local link metadata.
- **Meetings Tab & Group Overview:** Search bar with **Keyword** (SQLite FTS5 / SwiftData), **Semantic** (Gemini embeddings), and **Ask** mode (`POST /ask` answering across a group or all meetings with clickable citations opening source MoM). Groups listed first (name, count, last date), standalone meetings below. `Group Overview` shows current state (decisions, open questions, action item status, what changed), timeline of meetings, and Brief card (text + play) — zero vague percentages.
- **New Meeting Flow:** Instant record vs Standard setup; 1st meeting skips linking, 2nd+ shows Linked/Not linked with Group + standalone picker.
- **Verify:** Build + unit/UI tests + lint + security scan + backend load test.

### Phase E: Notes, Attachments, PDF Export & E2EE Share Links
- **Notes & Attachments:** Typed meeting notes; `PhotosPicker`, `VisionKit` document scanner, `fileImporter`, `QuickLook` preview (`QLPreviewController`).
- **PDF Export:** `PDFKit` / `UIGraphicsPDFRenderer` clean MoM PDF (`"Send as PDF"`, nothing stored on server) via `ShareLink` / `UIActivityViewController`.
- **E2EE Share Links:**
  - Client encrypts read-only snapshot JSON on-device with `CryptoKit` `AES.GCM` (256-bit key placed strictly in `#key` URL fragment).
  - `POST /shares` uploads `{ciphertext, nonce, expires_in: 24h|7d|30d, as_of}` → returns `>=128-bit` random token.
  - `GET /s/{token}` serves static HTML/CSS/JS that decrypts via WebCrypto in-browser, showing `"as of"` time and expiry. Hard-deletes on expiry or `DELETE /shares/{token}`. No listing on server; rate-limited; old `POST /p/{token}/update` deleted.
  - `"Shared links"` management screen in iOS listing active links, expiry, and Revoke action.
- **Verify:** Build + unit tests (AES-GCM encrypt/decrypt parity between Swift `CryptoKit` & Web/Python test vector, expiry hard delete, revoke hard delete, rate limits) + lint + security scan + backend load test.

### Phase F: v1.1 Features
- **Speaker Labelling Sheet:** Optional `"Name speakers"` sheet in MoM with short audio clip playback per `Speaker 1..N`, participant suggestions, and share-review recommendation.
- **Apple Watch Remote:** `WatchConnectivity` remote start/stop, Series 9+ gesture/compatibility check, explicit error message when iPhone cannot activate mic from background.
- **Reminders & Issue Trackers:** Full `EventKit` Reminders export; `IssueTrackerProvider` protocol + `ASWebAuthenticationSession` OAuth 2.0 flow for **Asana** and **Jira** one-way push (disabled with clear `"Connect"` state when credentials are absent — zero faking).
- **Attachment OCR:** `Vision` (`VNRecognizeTextRequest`) extracts text from image/scanned attachments and appends it to meeting context.
- **Verify:** Build + unit tests + lint + security scan + backend load test.

### Phase G: Accessibility, Polish, Notifications & Eval Harness (`#if DEBUG`)
- **Accessibility & HIG Polish:** Full VoiceOver labels/hints on every control, Dynamic Type up to accessibility XXL, `accessibilityReduceMotion` support, contrast verification, non-visual audio level alternative to waveform, captions/transcript follow-along during audio snippet playback, skeleton loaders, thoughtful empty states.
- **Local Notifications:** Gap reminder, MoM ready, review reminder via `UserNotifications`.
- **Debug Settings & Eval Screen (`#if DEBUG` only):**
  - Explicit `"Demo data"` toggle (strictly Debug-only).
  - `"Eval"` screen: per-meeting transcription engine, raw transcript, per-stage latencies, input/output tokens, estimated cost, model name, validation errors; side-by-side re-run of saved recording with different engine (`Gemini` vs `SpeechAnalyzer`) or backend-allowed model; export run (transcript + MoM JSON + metrics, NO audio) via `ShareLink`.
- **Final Verification Gate:** Clean Debug & Release builds (verifying Eval & Demo toggles are absent in Release), full backend & iOS unit tests, lint, security/dependency audit, and 50+ concurrent load test, plus explicit report of hardware-only items (physical iPhone mic/App Attest/Watch/external OAuth credentials).

---

## 5. Verification Standard (Run After Every Phase)
1. **iOS Build & Tests:** `xcodebuild -scheme Ease_0 -destination "generic/platform=iOS Simulator" ... build` (and `test` once test target is added via `project.yml`).
2. **Backend Unit & Integration Tests:** `backend/.venv/bin/python -m pytest backend/tests -v`.
3. **Lint:** Python (`ruff` / `flake8` / `py_compile`) + Swift (`swiftlint` if available / compiler warnings-as-checks).
4. **Security & Dependency Scan:** `pip-audit` + `semgrep` / `bandit` (and secret-grep check for keys/PII logging).
5. **Load Test:** Async script submitting $\ge 50$ concurrent job requests to FastAPI (`POST /jobs/meetings` + poll + `ack`), asserting 0 server 5xx errors and clean post-ack deletion.
