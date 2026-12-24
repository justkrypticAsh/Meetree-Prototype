# EASE — Testing, LAN Deployment & Free-Team Runbook

This guide covers running the stateless FastAPI backend on your Mac over your LAN, installing the **Debug** build onto your physical iPhone with a **Free Personal Apple Developer Team** (`DZ2RLD3VL4`), running a 10-minute Hinglish end-to-end test script, using the `#if DEBUG` Eval harness, and reviewing what is unavailable or unverified on a free team / Simulator.

---

## 1. Backend Setup (Mac LAN Server)

### 1.1 Configure `backend/.env`
Edit `backend/.env` (untracked by `.gitignore`) and replace the placeholder Gemini key with your rotated key:

```env
GEMINI_API_KEY=<YOUR_NEW_GEMINI_API_KEY>
GEMINI_MODEL=gemini-2.5-flash
GEMINI_ALLOWED_MODELS=gemini-2.5-flash,gemini-2.5-pro,gemini-3.5-flash-lite,gemini-3.1-flash-lite,gemini-3.1-pro-preview
GEMINI_EMBEDDING_MODEL=gemini-embedding-001
DEVICE_AUTH_SECRET=<RANDOM_DEV_SECRET>
SERVER_AT_REST_SECRET=<RANDOM_32_BYTE_DEV_SECRET>
DATABASE_PATH=ease_ephemeral.db
UPLOAD_DIR=uploads_ephemeral
JOB_TTL_HOURS=24
HOST=0.0.0.0
PORT=8000
```

> **Security Note:** Do not reuse any previously committed key. Never commit `backend/.env`. Audio and transcripts are processed in plaintext by Google Gemini during job inference, encrypted at rest only while queued, and hard-deleted on device `ack` (or automatically within `JOB_TTL_HOURS=24`).

### 1.2 Start the Backend Over LAN
Find your Mac's Wi-Fi LAN IP address:
```bash
ipconfig getifaddr en0
```
Example output: `192.168.1.42`.

Start FastAPI bound to `0.0.0.0:8000` using the virtual environment Python directly:
```bash
backend/.venv/bin/python -m uvicorn backend.app.main:app --host 0.0.0.0 --port 8000
```

Verify locally:
```bash
curl http://127.0.0.1:8000/health
```

---

## 2. Install Debug Build on Physical iPhone (Free Personal Team)

The project uses `project.yml` configured with `DEVELOPMENT_TEAM: "DZ2RLD3VL4"`, `CODE_SIGN_STYLE: Automatic`, iOS 26 deployment target, and `DEV_FREE_TEAM` active compilation condition (SwiftData local-only, no CloudKit/Push/App Attest/App Groups entitlements).

1. Connect your physical iPhone via USB (on the same Wi-Fi network as your Mac) and unlock it.
2. Regenerate the Xcode project if needed and open it:
   ```bash
   xcodegen generate
   open Ease_0.xcodeproj
   ```
3. In Xcode, select your physical iPhone as the run destination, ensure scheme **`Ease_0`** (Debug config) is selected, and press **Cmd+R** (`Product > Run`).
   - Targets built: `Ease_0` (`com.ashishkumarsharma.ease`) and `EaseWidgetExtension` (`com.ashishkumarsharma.ease.widgets`).
4. On iPhone: if prompted on first personal-team install, go to **Settings > General > VPN & Device Management**, tap your personal Apple ID developer certificate, and tap **Trust**.
5. Grant permissions when prompted during flow (Microphone, Speech Recognition if testing Apple STT, Calendar, Reminders, Notifications, Face ID if enabling App Lock).
3. In EASE, open **Desk > Profile avatar** -> **Settings** -> **Server Connection**, verify `http://192.168.1.35:8000` (or your Mac's current LAN IP), tap **Connect**, and confirm it reports `Connected · Gemini Ready (...)`.

> **ATS Note:** `Debug` sets `NSAllowsLocalNetworking = YES` so HTTP LAN requests to `http://<LAN_IP>:8000` work while keeping `NSAllowsArbitraryLoads = NO`. `Release` sets `NSAllowsLocalNetworking = NO` and requires HTTPS.

---

## 3. 10-Minute End-to-End Hinglish Test Script

### Minute 0–1: First Launch Consent
1. Launch EASE fresh.
2. Verify **Welcome to EASE** consent explainer appears explaining participant consent, iPhone-first memory, and honest Gemini plaintext processing.
3. Tap **Continue** to land on **Desk**.

### Minute 1–4: Record Meeting #1 (Unlinked Hinglish Discussion)
1. Tap the standalone **Record** button in the **bottom-right corner** (separate from the compact **Desk / Meetings** pill in the bottom-left corner).
2. Confirm the consent gate: toggle **"I've told the participants"** and tap **Start Recording**. Notice Meeting #1 asks nothing about linking (first meeting).
3. Speak ~20–30 seconds in Hinglish, e.g.:
   > *"Haan toh aaj Q1 Mumbai launch plan final karte hain. Beta build hum log next Friday ko ship karenge. Lekin pricing tier abhi open question hai, Ananya se Wednesday tak confirm karna hai. Aur backend Gemini key aaj shaam tak rotate karni hai."*
4. Watch timer, waveform, and Dynamic Island / Lock Screen **Live Activity**. Pause and resume once, then tap **Stop & Process**.
5. Wait on the **Processing** screen (or navigate back to Desk — polling runs while app is in foreground and fires a local notification when finished).
6. Open the completed MoM:
   - Verify **Gemini STT** badge, verbatim Hinglish summary, Key Points, Decisions (`evidence` quote + timestamp), Open Questions, and Action Items (`no owner` field).
   - Notice the AI suggestion / unlinked chip at the top and **60–90s Brief** card (tap **Play** to test `AVSpeechSynthesizer` read-aloud).
   - Tap **Mark as Reviewed** at the bottom so **Share** becomes enabled.

### Minute 4–7: Record Meeting #2 & Link into Connected Memory
1. Start a second recording (or tap **+** in **Meetings** -> **Standard Setup**).
2. Enter title *"Mumbai Launch Follow-up"*, switch to **Linked**, and link it to Meeting #1 (creates a `MeetingGroup` such as *Mumbai Launch*).
3. Confirm consent gate (**remembered per session** check or re-confirm) and speak ~20–30 seconds continuing Meeting #1, e.g.:
   > *"Update hai Mumbai launch par: Friday ki jagah ab Monday morning ship kar rahe hain kyunki Ananya ne pricing approve kar di hai — starter pack 499 rupees rahega. Action item: App Store screenshots Sunday night tak upload karne hain."*
4. After processing completes, open Meeting #2's MoM:
   - Check the **Connections** section at the very top (`UPDATES` / `CONFIRMS` pointing to Meeting #1, tappable to jump to Meeting #1).
   - Tap a group chip to open **Group Overview**: verify Decisions, Open Questions, Action Item status, timeline of both meetings, and updated spoken **Brief**.
   - Test **"This is wrong"** via long-press / context menu on an extracted item to revise it and update the group brief.

### Minute 7–8: Action Items, Apple Reminders & Desk
1. From Meeting #2 MoM, tap **View Action Items**.
2. Swipe right/left on items to mark **Done** or **Not Relevant**; expand **As mentioned** to see verbatim Hinglish evidence.
3. Open the menu (`...`) -> **Export to Reminders** and verify the open action item appears inside Apple's **Reminders** app.
4. Return to **Desk**: verify **What Changed** shows the new connection from Meeting #2 and **Action Items** reflects live updates. Also tap the **Calendar** icon (`top-right`), tap `+` to schedule a meeting, and confirm a real event appears in Apple **Calendar**.

### Minute 8–9: Semantic Search & Ask Mode
1. Open the **Meetings** tab and tap the search bar.
2. Switch mode picker to **Ask**, choose **All Meetings** or your group, and ask:
   > *"Pricing tier kya final hui aur launch kab hai?"*
3. Verify Gemini returns an answer in context with clickable citations that navigate directly to the cited MoM.

### Minute 9–10: Siri / Shortcuts, PDF Export & E2EE Share Link
1. Say to Siri on iPhone: *"Start recording in Ease_0"* (or run **Start Recording** in the Shortcuts app) -> EASE opens and enters recording setup.
2. Inside a reviewed MoM, tap **Share**:
   - Tap **Send as PDF** -> verify native share sheet exports the PDF locally (zero server storage).
   - Choose expiry `24h`, tap **Create Encrypted Share Link**, then open `http://<YOUR_MAC_LAN_IP>:8000/s/<token>#<key>` in Safari on your iPhone/Mac: verify WebCrypto decrypts the read-only summary + `as of` timestamp + expiry in browser, while `GET /s/<token>` HTML contains zero plaintext.
   - Go to **Settings > Shared Links** and **Revoke** the link -> reloading the browser link now shows not found / revoked.

---

## 4. Using the Debug Eval Test Harness (`#if DEBUG` Only)

> **Release Safety:** `DebugEvalView` and `DebugDemoDataManager` are wrapped in `#if DEBUG` and compiled out of `Release` builds.

1. Open **Desk > Profile avatar > Settings > Developer & Eval Tools**.
2. **Meeting Language / Engine Override:** Choose between `Auto (EN, Hindi & Hinglish)` (Apple `SpeechAnalyzer` handles EN/HI on-device with millisecond timestamps; Gemini handles mixed Hinglish, diarization, extraction & links), `Hindi (Apple On-Device)`, `English (Apple On-Device)`, or `Hinglish Mixed (Gemini Audio)`.
3. **Demo Data:** Keep **OFF** for real testing; optionally toggle ON only to inspect sample data layout.
4. Tap **Eval Test Harness** -> pick any recorded meeting:
   - Inspect engine used, model name, STT latency, extraction latency, total latency, input/output tokens, estimated cost (USD), validation retries/errors, and verbatim segments.
   - Under **Re-run & Compare**, pick a different engine (`Apple SpeechAnalyzer` or `Gemini STT`) and an allowlisted server model, tap **Re-run Saved Audio**, and inspect the **Side-by-Side Comparison** (Original vs Re-run latencies, counts, summary, transcript preview).
   - Tap **Export Eval JSON** to share transcript + MoM JSON + metrics (**never includes audio**) via the system share sheet.

---

## 5. Plain List: Not Verified or Unavailable on a Free Personal Team

1. **Silent APNs Push Notifications (`paid account required`):**
   - `Push Notifications` capability is not available on a free personal team (`DEV_FREE_TEAM`). Job completion works via foreground polling (`BackgroundJobCoordinator`) + local `UNUserNotificationCenter` notification while the app is active/backgrounded briefly.
2. **iCloud / CloudKit Private Sync (`paid account required`):**
   - CloudKit container sync is disabled in `DEV_FREE_TEAM`; `SwiftData` runs local-only on the iPhone (`ModelConfiguration(..., cloudKitDatabase: .none)`).
3. **Apple DeviceCheck / App Attest (`paid account required`):**
   - Device identity uses a per-install Keychain HMAC token (`POST /auth/register-device` with `attestation_mode="keychain_hmac"`) rather than hardware App Attest.
4. **App Groups Between App & Widget Extension (`paid account required`):**
   - `EaseWidgetExtension` renders the Live Activity & Dynamic Island (`EaseRecordingAttributes`) without shared App Groups; Pause/Stop controls open `ease://recording/pause` and `ease://recording/stop` deep links.
5. **Physical Apple Watch Remote Companion (`unverified hardware`):**
   - `WatchConnectivityManager` compiles and checks paired/reachable state, and handles background mic unavailability cleanly, but physical Watch app UI / hardware pairing could not be verified in Simulator without a paired physical Apple Watch (Series 9+ for Double Tap gestures).
6. **Physical iPhone Audio Interruptions & Background Mic (`unverified on Simulator`):**
   - Phone calls, Siri interruption handling, route changes, Action Button mapping, Lock Screen Dynamic Island rendering, VisionKit camera document scanner, and Face ID prompt require running on a physical iPhone (Simulator verified compilation & logic, not hardware sensors).
7. **Asana & Jira One-Way Push (`external OAuth credentials required`):**
   - Both implement `IssueTrackerProvider` + `ASWebAuthenticationSession` and intentionally render **disabled `"Connect"`** buttons in Settings/Action Items because client OAuth credentials (`ASANA_CLIENT_ID`, `JIRA_CLIENT_ID`) are not supplied.
8. **Live Google Gemini End-to-End Audio Run (`API key rotated / user action needed`):**
   - The previously hardcoded API key was removed from `backend/.env` and replaced with `REPLACE_WITH_NEW_GEMINI_API_KEY`. Live `run_sample.py` / Gemini HTTP calls cannot pass until you insert your new Gemini API key in `backend/.env`.
