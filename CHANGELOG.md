# Changelog — RaM tv

## 2.0 (build 4) — Global Edition, phase 1 · iPhone & iPad

### Foundation
- **Sources load in parallel.** Several sources refresh at the same time instead of one after another.
- **A broken source no longer empties the library.** If one server fails, its last good channels and titles stay; only the sources that answered are replaced.
- **No freeze with very large playlists.** Splitting the library into channels, films, series and groups now happens off the main thread (tested with 100,000 items).
- **Faster cold start.** The saved library is read from disk in the background; skeleton placeholders show meanwhile instead of a spinner.
- **Removing a source** drops only its items, without re-downloading the others.
- **Refresh is never run twice at once** (a second request waits for the running one).
- **Continue Watching is protected.** Live channels (last 20) and films/episodes (last 30) are kept in separate limits, so zapping through channels never pushes a half-watched film out.

### Sources
- **Each source shows its status:** green/orange/red dot, number of items, time of last update, last error.
- **Xtream subscription end date** is shown (orange in the last 7 days, red when ended), as reported by the server.
- **A new source is checked before saving** (login, reachability, empty playlist, expired subscription) with a clear message and a "Save anyway" option.
- Sources can be reordered.

### Design
- **RaM Blue #2454FF** as the brand colour; Pure White by day, Midnight #101014 at night.
- **New OLED black mode** (pure #000000 backgrounds).
- Display mode order: Follow system · Day · Night · OLED.
- **Card titles use two lines** instead of being cut after one.
- **Library grid adapts** to the screen: 3 columns on iPhone, more on iPad and in landscape.

### Home
- **Reorder or hide every home row** (Settings › Appearance › Home rows).
- **New Watch Later row.** The ＋ button on the hero adds films and series; the heart is for live channels.
- **No repeated titles:** items already in Continue Watching or Watch Later are not repeated in the Movies/Series rows.
- **Pull to refresh.**
- **Long-press any card:** play, add/remove favourite, add/remove Watch Later.

### Live
- **Instant channel search** inside the current category (Arabic-aware: أ/إ/آ, ة/ه, ى/ي, harakat ignored).

### Player
- **Sleep timer:** 15, 30, 45, 60, 90 or 120 minutes; the moon icon turns blue while it runs.

### Settings
- Regrouped Apple-style into these sections:
  - Sources
  - Appearance
  - Storage (saved library size, clear artwork cache)
  - Diagnostics
  - Advanced (TMDB key, credits)
  - About (version and build)
- The demo button was removed; no test content ships in the app.

### Tests
- New `GlobalEditionTests` cover:
  - catalog split, group order and de-duplication
  - 100k-item build time
  - keeping a failed source's items
  - separate recents limits
  - home layout encoding
  - OLED colours
  - Arabic strings

### Not in this release (planned, honest status)
See `docs/GLOBAL_EDITION_STATUS.md`.
