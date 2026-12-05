# RaM tv Global Edition — status by phase

This file says what is done, what is partly done and what is not started. Nothing here is claimed without code in the repository.

## How it is verified
- Every push builds the unsigned IPA on a macOS runner (`build.sh`) and runs the XCTest suite on an iPhone simulator (`tools/test_ios.sh`).
- There is no Mac or iPhone in this development environment, so UI tests and on-device performance profiling (Instruments: launch time, memory, frame rate, energy) are **not** run yet. Times in this file are from unit tests only.

## Phase 1 — Foundation
| Item | Status |
|---|---|
| Parallel source refresh, failed source keeps old items | Done |
| Library split off the main thread, async cold-start cache | Done |
| Per-source status, Xtream expiry and connection limit | Done |
| Check a source before saving | Done |
| Separate live / VOD recents | Done |
| Credentials in Keychain | Already present. Note: when the Keychain refuses (some sideload setups) the password falls back to UserDefaults. |
| Item cache format (JSON) | Unchanged. A SQLite/indexed store is the next step for libraries far beyond 100k. |

## Phase 2 — Premium experience
| Item | Status |
|---|---|
| Brand palette, OLED mode, system appearance | Done |
| Home rows reorder/hide, Watch Later, skeletons, de-duplication | Done |
| Settings regrouped, Advanced section | Done |
| Two-line titles, adaptive library grid | Done |
| Liquid Glass (iOS 26 `glassEffect`) | Not started; needs the iOS 26 SDK on the CI runner and an availability check. |
| Brightness/volume swipe, lock screen, playback speed | Already present in the VLC player; not yet in the Apple player view. |
| Sleep timer | Done |

## Phase 3 — Sports & Live TV
- **EPG timeline view:** not started. Today the app has now/next from Xtream (`Epg.swift`).
- **XMLTV import:** not started.
- **Catch-up / timeshift:** not started.
- **RaM Instant** (pre-buffering the next and previous channel):
  - not started;
  - it must respect `max_connections`, which is now read from the server.
- **RaM MultiView:** not started.
- **RaM Sports Center:**
  - not started;
  - it needs a licensed sports data provider and its API key, and the choice of provider is yours.

## Phase 4 — Intelligence
- **Search:** Arabic-aware search exists. Spelling tolerance and actor search are not started.
- **Duplicate merging** (same film in several qualities or sources): not started.
- **RaM Stream Doctor:**
  - the base exists (Diagnostics screen, stream probe, start-up times);
  - a shareable report is not started.

## Phase 5 — Ecosystem
- **RaM Sync (iCloud/CloudKit):**
  - not started;
  - it needs an Apple Developer account with an iCloud container;
  - it cannot work in an unsigned or sideloaded IPA.
- **RaM Family** (profiles, PIN, Face ID): not started.

## Phase 6 — Release
- **Versioning:** version 2.0 (4).
- **Changelog:** in `CHANGELOG.md`.
- **Before/after performance numbers:** need a device run with Instruments.

## External services and keys
| Feature | Needs |
|---|---|
| Posters (TMDB) | TMDB API key: built in from the CI secret `TMDB_KEY`, or entered by the user |
| Sports Center | A licensed sports API (paid in most cases) |
| RaM Sync | Apple Developer Program + CloudKit container |
| Notifications before matches | Push or local notifications; local notifications need no server |
