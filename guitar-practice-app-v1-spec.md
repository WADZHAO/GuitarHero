# Guitar Practice Companion — v1 Spec

## What this is

A personal desktop practice companion for a rhythm guitarist developing lead chops in a blues-rock / Chinese rock vein (Clapton, 许巍). Runs on macOS, reads audio directly from a Fender Tonemaster Pro via USB (electric) and the same signal chain for acoustic (via pickup), stores everything locally. Built for one user (you), possibly shared with friends later.

The app's core value: **you tell it how long you have today, it tells you exactly what to do, and over weeks it balances your practice so nothing goes stale and nothing gets neglected.**

---

## Scope — what's in v1

- Structured onboarding to build your skill profile
- Session planner that generates today's practice based on time available + rotation logic
- Four practice tracks: Technique, Vocabulary, Song Study, Improvisation
- Support for both electric and acoustic guitar, with per-session guitar selection
- Self-rating after each exercise (nailed it / shaky / not yet)
- Metronome-based BPM ceiling tracking for technique exercises
- Pitch detection for scale and note-accuracy drills
- Auto-recording of every session to a local folder, organized by date
- Backing track library (~20-30 curated tracks) for improvisation
- Song study workflow: add a solo, mark phrase boundaries while watching a video, practice phrase by phrase
- Plateau and neglect alerts with strict confidence thresholds
- Progress dashboard showing trends across skills over time

## Scope — what's NOT in v1

- LLM-powered features (conversational onboarding, solo analysis) — deferred to v2
- Cloud sync / multi-device
- Full audio analysis (tone, timing micro-feedback)
- Auto-transcription of YouTube/Bilibili videos
- Sharing features
- Mobile version

---

## Tech stack

- **Language:** Swift
- **UI:** SwiftUI
- **Audio:** AVFoundation + AudioKit (for pitch detection and metronome)
- **Database:** SQLite via GRDB.swift
- **Audio recording:** stored as compressed `.m4a` in `~/Documents/GuitarPractice/Recordings/YYYY-MM-DD/`
- **Backing tracks:** bundled `.mp3` files in app resources, plus a user folder for your own additions
- **No network calls, no cloud, no API costs**

---

## Hardware setup

- **Electric:** Guitar → Fender Tonemaster Pro → USB to MacBook
- **Acoustic:** Acoustic guitar (with pickup) → Tonemaster Pro (or direct interface) → USB to MacBook
- App detects whichever input is active in macOS Sound settings
- Session start asks: "which guitar today?" (defaults to last used)

---

## The four practice tracks

Every session pulls from 2–4 of these based on time available and rotation logic. Exercises are tagged as electric-focused, acoustic-focused, or guitar-agnostic — the app suggests appropriate exercises based on which guitar you chose for the session.

### Technique
Fundamental lead mechanics. Each exercise has a current BPM ceiling that you push up over time.

Starter exercises:
- Chromatic 1-2-3-4 warmup (both)
- Alternate picking on a single string (both)
- Pentatonic box 1 ascending/descending (both)
- Three-note-per-string patterns (both)
- Bending accuracy drill (electric-focused)
- Vibrato (electric-focused)
- Legato — hammer-ons, pull-offs (both)
- String skipping (both)
- Fingerpicking patterns (acoustic-focused)
- Travis picking (acoustic-focused)

### Vocabulary
Licks and phrasing building blocks, especially in the Clapton / 许巍 idiom.

Starter content:
- Blues box 1 licks (classic Clapton vocabulary)
- Minor pentatonic phrasing ideas
- Blues turnarounds
- Call-and-response phrases
- Melodic rock phrasing (许巍-style)

### Song Study
Work on a specific solo. Paste in a link (YouTube / Bilibili), watch with on-screen tab, mark phrase boundaries as you go. Practice one phrase at a time until it's clean, then stitch them together.

### Improvisation
Free jamming over a backing track. Quick-pick interface: choose key, tempo, feel. App records your playing while you jam so you can listen back.

---

## Session flow

1. Open app → "Today" screen shows your planned session
2. Select guitar (electric / acoustic) — defaults to last used
3. Tap session length: 20 / 30 / 45 / 60 min (or custom)
4. App generates session: blocks of exercises across 2–4 tracks, filtered for the selected guitar
5. You work through each block. Metronome and backing tracks play through your Mac output
6. After each block, you rate it: **nailed it** / **shaky** / **not yet**
7. Audio records continuously in the background
8. End of session: summary screen (what you did, what improved, what's next time)

Example 45-min electric session:
- 5 min — Chromatic warmup at current BPM ceiling (Technique)
- 10 min — Pentatonic box 1 drill, push for new BPM ceiling (Technique)
- 15 min — Work on phrase 3 of current solo (Song Study)
- 15 min — Jam over blues shuffle in A (Improvisation)

---

## The rotation engine

Rules-based, no LLM required.

**Each skill has:**
- Last-practiced timestamp
- Recent ratings (last 6 sessions)
- BPM ceiling (for technique) or familiarity score (for vocabulary/songs)
- Guitar compatibility tag (electric / acoustic / both)

**Session generator logic:**
- Filter skills by today's selected guitar
- Score each skill by `staleness × priority × (1 − recent_rating_avg)`
- Pick top skills for today's session, respecting track balance (don't skip a whole track for a week)
- Insert one "push" exercise per session (slightly above your current level)
- Insert one "win" exercise per session (something you know you can nail — confidence builder)

**Neglect alert:** fires if a skill hasn't been touched in 10+ days. Soft message, easy to dismiss.

**Plateau alert:** fires only when ALL of these are true:
- Skill rating trend is flat/declining across 6+ sessions over 14+ days
- Skill has actually been practiced ≥4 times in that window
- Adjacent skills in the same track have improved

Alert includes a "mute for 2 weeks" button.

---

## Onboarding (v1 — structured form, no LLM)

First launch walks through:

1. **Who are you as a player?** — Years playing, main role (rhythm), bands/styles you play
2. **Which guitars do you practice?** — Checkboxes for electric / acoustic. For each, a one-line note on your setup (e.g., "Strat → Tonemaster USB", "Taylor with pickup → Tonemaster input 2")
3. **Your guitar heroes** — Pick 1–5 from a list (Clapton, SRV, Gilmour, 许巍, 窦唯, etc.) or add your own
4. **Skill self-assessment** — Rate yourself 1–5 on each skill in each track (takes ~5 min)
5. **Current BPM ceilings** — For each technique exercise, tap along to find a comfortable tempo
6. **Goals** — Pick 1–3: "solo over blues changes," "learn [specific solo]," "clean vibrato," etc.
7. **Schedule** — How many days per week do you plan to practice? Average session length?
8. **Hardware check** — Confirm audio inputs are detected. Test recording on each.

Output: a fully seeded skill profile ready for day 1.

---

## Data model (SQLite)

**skills**
- id, name, track, guitar_compatibility (electric/acoustic/both), current_level, bpm_ceiling, last_practiced_at, created_at

**sessions**
- id, date, guitar_used (electric/acoustic), planned_duration_min, actual_duration_min, recording_path, notes

**session_blocks**
- id, session_id, skill_id, duration_min, exercise_type, rating (nailed/shaky/not_yet), bpm_achieved, notes

**songs** (for song study)
- id, title, artist, source_url, difficulty, status (learning / shelved / mastered)

**song_phrases**
- id, song_id, order, start_timestamp, end_timestamp, description, difficulty, rating, last_practiced_at

**backing_tracks**
- id, title, key, tempo, feel (blues_shuffle / slow_blues / rock / ballad / etc.), file_path, duration_sec

**alerts_muted**
- id, skill_id, alert_type, muted_until

---

## Audio recording

- Input: whichever device is currently selected in macOS (typically Tonemaster Pro)
- Format: `.m4a`, AAC, 128kbps — good quality, reasonable file size (~1MB/min)
- Storage: `~/Documents/GuitarPractice/Recordings/YYYY-MM-DD/session-HHMMSS.m4a`
- Each session is one continuous file; block boundaries are timestamped in the database so you can jump to "my pentatonic drill from Tuesday" in the review screen
- Old recordings: kept forever by default. Settings option to auto-delete after N days.

---

## UI — main screens

1. **Today** — Big "Start Session" button, today's plan, guitar selector, duration selector
2. **Session** — Current exercise, timer, metronome, rating buttons, "next" button
3. **Progress** — Skill charts over time, BPM ceiling trends, plateau/neglect alerts
4. **Songs** — List of solos you're working on, click to enter phrase-by-phrase practice
5. **Review** — Scrub back through past session recordings
6. **Settings** — Audio input, storage, alert thresholds, backing track folder

---

## Backing track library (v1)

Build a library of ~25 tracks covering your style:

- Blues shuffle in A, E, G (slow / medium / fast = 9 tracks)
- Slow blues in A, C (2 tracks)
- Rock in A minor, D minor, E minor, G minor (4 tracks)
- 6/8 ballad feel in C, E minor (2 tracks)
- 许巍-style mid-tempo rock in A, D, E (3 tracks)
- A few odd ones for variety (5 tracks)

Sources: Creative Commons libraries first, supplement with ones you record yourself (rhythm guitar + bass + drums — you already have the rig).

---

## Build order (rough milestones)

**Milestone 1 — Foundations (get something running)**
- Swift project setup, SwiftUI skeleton
- SQLite integration, data model
- Audio input detection + basic recording
- Metronome

**Milestone 2 — Core loop**
- Onboarding flow
- Session planner (rules engine)
- Session execution UI with rating
- Progress tracking

**Milestone 3 — Content**
- Starter exercises across all four tracks
- Backing track library loaded in
- Song study workflow

**Milestone 4 — Intelligence**
- Rotation engine tuning
- Neglect and plateau alerts
- Progress dashboard with charts

**Milestone 5 — Polish**
- Recording review / scrub-back UI
- Settings
- Pitch detection for accuracy drills

We don't need to hit these in one sprint — we'll build Milestone 1 first and see how it feels before committing to the rest.

---

## Workflow — how we build together

- **This chat** — planning, design decisions, spec changes, debugging conceptual issues, reviewing screenshots, discussing what to build next. The "product manager + architect" conversations.
- **Claude Code (terminal on your Mac)** — writing Swift files, running builds, fixing compiler errors, iterating on UI, managing the codebase. The "engineer" work.
- **Claude Max 5x subscription** covers Claude Code usage at no extra cost.

---

## Open items for later

- LLM-powered solo breakdown
- LLM-powered conversational onboarding
- Auto-transcription of videos without tabs
- Sharing / multi-user support
- Mobile companion for logging ideas on the go
- Export practice history as CSV/PDF

---

## Next step — action items

When you're back at your MacBook:

1. **Install Xcode** from the Mac App Store (~15 GB download, kick it off early)
2. **Check audio inputs** — System Settings → Sound → Input tab. Confirm Tonemaster Pro appears when plugged in; confirm acoustic signal comes through when you play.
3. **Install Claude Code** — instructions at docs.claude.com (quick npm install)
4. **Ping me back here** — we'll create the Xcode project together and start Milestone 1
