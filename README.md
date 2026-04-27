# GuitarHero

A personal macOS guitar practice companion that tells you what to practice today, based on what you've been working on, how it's been going, and how much time you have.

Local-only — no network, no cloud, no signups. SwiftUI. Built around a rules-based rotation engine that balances four practice tracks (Technique, Vocabulary, Song Study, Improvisation) so nothing goes stale and nothing gets neglected.

## What it does

- **Today.** Say "I have 30 minutes," and the app generates a session: blocks of exercises across multiple tracks, one *push* exercise (slightly above your current level), one *win* (something you can nail).
- **Sessions.** Work through each block with a metronome, an embedded YouTube player (for song-study blocks), or a backing track (for improv blocks). Audio records continuously to one `.m4a` per session. Rate each block — *nailed it* / *shaky* / *not yet* — and ratings flow back into the rotation logic.
- **Song Study.** Paste a YouTube URL, mark phrase boundaries while watching, then practice phrases on a loop with adjustable playback speed.
- **Free Improv.** Drop backing tracks into a folder, optionally describe them in a sidecar `tracks.json`, and jam over them while the app records.
- **Progress.** Practice calendar heatmap, per-skill BPM ceiling chart, 30-day rating distribution, skill activity table.
- **Alerts.** Soft nudges when a skill hasn't been touched in 10+ days, or when a skill plateaus (≥4 blocks over 14 days with flat-or-declining trend, gated on global practice activity to avoid noise during slow weeks).
- **History.** Scrub-back any past session with click-to-jump block markers. Manage jams and ad-hoc phrase recordings.
- **Tuner.** Built-in pitch detection via Accelerate vDSP autocorrelation; toggle on during practice for live note + cents display.

## Tech stack

- **Swift** + **SwiftUI** (macOS deployment target 26.4)
- **GRDB.swift** for SQLite persistence
- **AVFoundation** for audio capture, playback, and the metronome
- **Accelerate** (vDSP) for the pitch detector
- **WebKit** + YouTube IFrame Player API for embedded video
- **Apple Charts** for the progress dashboard

GRDB is the only third-party dependency.

## Status

v1 spec is complete (milestones M1–M5, see [`guitar-practice-app-v1-spec.md`](guitar-practice-app-v1-spec.md)). 42 unit tests passing. Architecture notes live in [`CLAUDE.md`](CLAUDE.md).

## Build & run

Open `GuitarHero.xcodeproj` in Xcode and Run. Or, from the command line:

```bash
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero \
  -configuration Debug -destination 'platform=macOS' build
```

Run unit tests:

```bash
xcodebuild -project GuitarHero.xcodeproj -scheme GuitarHero \
  -destination 'platform=macOS' test -only-testing:GuitarHeroTests
```

First launch:
1. macOS prompts for microphone access — grant it. The app uses Hardened Runtime + the `com.apple.security.device.audio-input` entitlement so the prompt fires correctly.
2. Walk through onboarding (which guitars, skill self-ratings, BPM ceilings).
3. Optionally drop `.mp3` / `.m4a` / `.wav` backing tracks into `~/Documents/GuitarPractice/BackingTracks/`.

Recordings, session DB, and backing tracks all live under your home folder — nothing leaves the machine.

## Repository layout

```
GuitarHero/
  App/                  @main entry
  Models/               Plain data + GRDB record types
  Database/             Migrations + repositories
  Services/
    Audio/              Input picker, recorder, metronome, tuner
    Session/            RotationEngine, SessionEngine, view-model
    Alerts/             AlertEngine (neglect + plateau)
    BackingTracks/      Filesystem ↔ DB sync
  Views/
    Today/              Main screen + alerts banner
    Session/            Block dispatch (skill / phrase / improv), summary
    Songs/              Library, detail, phrase practice, YouTube player
    FreeImprov/
    Progress/           4-chart dashboard
    History/            Session player + ad-hoc playback
    Settings/
    Onboarding/

GuitarHeroTests/        Swift Testing — engine + library logic
```

The product spec, written before any code, drove the build:
[`guitar-practice-app-v1-spec.md`](guitar-practice-app-v1-spec.md).

## Notes

- **YouTube only for video playback.** Some videos disable embedding (artist's choice); the app shows a banner and disables phrase marking when that happens. Bilibili and other hosts aren't supported in v1.
- **Multichannel input devices.** Recording sums all input channels into mono, so signal on any USB channel of a multi-channel interface (e.g. Fender Tonemaster Pro's 4 channels) ends up in the recording. If your interface only sends a dry signal to USB, configure its routing matrix to send the post-effects mix instead — the app records faithfully whatever the device sends.
- **AI-assisted.** Built collaboratively with Claude Code; commit history reflects that.

## License

Not yet licensed — defaults to "all rights reserved" until a `LICENSE` file is added.
