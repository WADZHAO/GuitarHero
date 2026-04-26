# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project status

The product spec (`guitar-practice-app-v1-spec.md`) is the source of truth for *intent*. The code is the source of truth for *current reality*. When they disagree, surface it explicitly before deviating.

The spec defines: a **macOS-only**, **local-only** personal practice companion (no network, no cloud), four practice tracks (Technique / Vocabulary / Song Study / Improvisation), the SQLite schema, audio recording layout under `~/Documents/GuitarPractice/Recordings/YYYY-MM-DD/`, and milestones M1–M5.

**Where the build is now (M1 + M2 + M3 + M4 + M5 done — full v1 spec shipped):**

- M1 (foundations) — Xcode project, GRDB via SPM (pinned to upToNextMajor 6.0.0), v1 schema, audio input enumeration + device picker, `AVAudioEngine`-based recording to `.m4a`, sample-accurate `Metronome`.
- M2 (core loop) — v2 migration adds `priority` column and seeds 15 starter exercises (technique + vocabulary). Pure-function `RotationEngine` plans sessions. Pure state-machine `SessionEngine` emits events. `SessionViewModel` wires events to `Metronome` + `RecordingService` + repositories. First-launch onboarding screen captures guitars, self-ratings, and BPM ceilings. Pause/resume.
- M3 (content) — Song Study with embedded YouTube playback (WKWebView + IFrame Player API), in-session "mark phrase: start/end" flow, phrase practice mode (looped video, recording, rating). Free Improv plays a backing track via `AVAudioPlayer` while `RecordingService` captures input only. Backing track library reads `~/Documents/GuitarPractice/BackingTracks/` with optional sidecar `tracks.json`; supports `.mp3`/`.m4a`/`.wav`.
- M4 (intelligence) — v3 migration adds `songs.priority`, `skills.kind` (real | pseudo), and rebuilds `session_blocks` with nullable `skill_id`/`session_id` + new `phrase_id` (CHECK enforces exactly one). Three improvisation pseudo-skills seeded. `RotationEngine` v2 plans phrases + pseudo-skills with same scoring formula; max 2 phrases per song per session. `SessionView` dispatches on `block.target` to skill / phrase / improvisation block bodies. `AlertEngine` (pure namespace) computes neglect (real skills, 10d threshold) and plateau (≥4 blocks/14d, recent ≤ earlier, global ≥8 gate). Today banner surfaces alerts with mute-2-weeks. Progress dashboard with practice calendar heatmap, per-skill BPM line chart, 30-day rating distribution (real-skill blocks only), skill activity table.
- M5 (polish) — v4 migration adds `session_blocks.started_at_offset_sec` for jump-to-block scrubbing. History view lists past sessions, jams, and ad-hoc phrase practice in one place; `AVPlayerView`-backed playback for sessions with clickable block-marker rows. Settings view with auto-delete recordings (Never/30/60/90), folder shortcuts, reset onboarding, app/DB metadata. `PitchDetector` (autocorrelation via Accelerate vDSP, parabolic peak interpolation) plus `TunerService` driving an in-session tuner widget (Hz + note + cents). 42 unit tests passing.

**v1 spec is complete.** Deferred (in spec but de-prioritised earlier): full onboarding (heroes/goals/schedule/hardware-check), interactive BPM tap-tempo, rotation-formula tuning. None block daily use.

## Architecture (M2)

```
View layer (SwiftUI)
└── SessionViewModel  ← single subscriber to engine events; owns side effects
    ├── SessionEngine        (pure state machine, AsyncStream<SessionEvent>)
    ├── Metronome            (AVAudioPlayerNode looping a beat-buffer)
    ├── RecordingService     (AVAudioEngine + tap → AVAudioFile m4a)
    └── Repositories         (SkillRepository, SessionRepository → GRDB)

RotationEngine (pure)  ← consumed by ContentView before constructing a SessionViewModel
└── inputs: [SkillSnapshot] from SkillRepository.fetchSnapshots(forGuitar:)
```

Engines are decoupled from audio and persistence on purpose. New runtime engines (e.g. a future `SongPracticeEngine`) should follow the same shape: emit events, let a coordinator/view-model handle side effects. See `memory/project_engine_coordinator_pattern.md` for the rationale.

**State locations**:
- SQLite at `~/Library/Application Support/GuitarHero/practice.sqlite` (managed by `AppDatabase.shared`).
- Recordings under `~/Documents/GuitarPractice/Recordings/YYYY-MM-DD/`. **App sandbox is intentionally OFF** to allow this path. Filename prefix indicates origin: `session-…m4a` (planned session), `phrase-…m4a` (Song Study phrase practice), `jam-…m4a` (Free Improv).
- Backing tracks at `~/Documents/GuitarPractice/BackingTracks/` with optional `tracks.json` sidecar. Filesystem + JSON are the source of truth; the `backing_tracks` SQLite table is rebuilt from a scan whenever Free Improv (or a session with an improv block) opens.
- First-launch onboarding flag and guitar selections in `UserDefaults` (`didOnboard`, `practicesElectric`, `practicesAcoustic`).

**Schema notes after v3** (`session_blocks` rebuild):
- `session_id` is nullable. Ad-hoc phrase practice (M3's `PhrasePracticeView`) inserts rows with `session_id = NULL` so the dashboard counts that practice.
- `skill_id` is nullable. Phrase blocks set `phrase_id` instead. CHECK constraint enforces exactly one.
- Skills are split by `kind`: `real` (the seeded technique/vocabulary skills) vs `pseudo` (the three Improvisation pseudo-skills the planner uses to schedule jam blocks). Dashboard, alerts, and most queries filter to `kind = 'real'`.

## Build, run, test

macOS app, `SDKROOT = macosx`, `MACOSX_DEPLOYMENT_TARGET = 26.4`, Swift 5 mode with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Bundle id: `com.yiming.GuitarHero`. No workspace — use the `.xcodeproj` directly.

```bash
# Build
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero -configuration Debug -destination 'platform=macOS' build

# All tests
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero -destination 'platform=macOS' test

# Just the unit tests (skip slow UI tests)
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero -destination 'platform=macOS' test -only-testing:GuitarHeroTests

# A single Swift Testing case — note the /Type/method form (XCTest uses /Class/method)
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero -destination 'platform=macOS' \
  -only-testing:GuitarHeroTests/RotationEngineTests/coldStartProducesPlanFromHighestPrioritySkills test
```

Open `GuitarHero.xcodeproj` to run interactively. First launch will prompt for Microphone access (sandbox off, so the prompt comes from `NSMicrophoneUsageDescription` in the generated Info.plist). The app reads whichever input device macOS has selected by default; the in-app picker on the Today screen overrides it via Core Audio.

## Repository quirks

- **File-system-synchronized groups.** The project uses `PBXFileSystemSynchronizedRootGroup` for `GuitarHero/`, `GuitarHeroTests/`, `GuitarHeroUITests/`. Drop a `.swift` file into the right folder and it's automatically included in the matching target — **do not edit `project.pbxproj` to add source files**. (Adding SPM packages or build-setting changes does require pbxproj edits, which we've done a couple of times and was uneventful.)
- **Two test targets, two frameworks.** `GuitarHeroTests` uses Swift Testing (`import Testing`, `@Test`, `#expect`). `GuitarHeroUITests` uses XCTest. Match what's already there.
- **`nonisolated` sweep.** Because `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, plain data types (model structs, GRDB record conformances, repository structs, `AppDatabase`, the `Migrations` enum) are explicitly marked `nonisolated`. Without that, GRDB's background reads/writes can't use them. New data/repo types should follow the same rule.
- **Audio tap closure.** `RecordingService.start()` captures the `AVAudioFile` and `AVAudioConverter` as locals in the tap closure rather than as `self` properties — keeps the audio-thread callback off the MainActor and avoids the actor-isolation problem.
- **GRDB version.** Pinned `upToNextMajor 6.0.0` via SPM; resolves to 6.29.x.

## Working with the user

- The user runs a separate "architect/PM" Claude conversation alongside Claude Code. Significant designs may be reviewed there before code lands. Lead with the design (rules/formula/state-machine), wait for greenlight, then implement.
- Defaults like "we'll figure it out later" don't fly — when deferring something, name it as a known limitation with a one-line note on what gets affected.
- Hardware: both electric and acoustic feed a Fender Tonemaster Pro → USB. The app must consume whichever input macOS currently has, not hardcode a device.
