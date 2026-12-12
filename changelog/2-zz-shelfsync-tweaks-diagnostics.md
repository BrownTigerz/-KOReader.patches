# ShelfSync Tweaks diagnostic changelog

`debug/2-zz-shelfsync-tweaks-diagnostics.lua`, newest first. Everything before 1.3.3 was moved here unchanged from the file on Dec 12, 2026.

## 1.3.3 (2026-12-12)

- Its first run is kept in `shelfsync-tweaks-diagnostics.state` (was a KOReader setting), so the Debugging Menu's Restart Timers starts it over like the other diagnostics. The old setting is removed once; that one start begins a new Stop After.
- "(until …)" and the "logging until" note show the date too when the time is on another day.
- The changelog moved to this file.

## 1.3.2 (2026-12-11)

- When Stop After is up it says so once in diagnostics.log (a silent log was a mystery), and a new version of the file starts over too (a copied file often keeps its old modified time).

## 1.3.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Before 1.3.1 (from the file)

```
  1.3.0  Logging time and stop-after can be set in Add-ons › Debugging (for
         all diagnostics or this one), and End Logging Now stops this log
         until the next start (debug timing contract v1). Defaults unchanged.
  1.2.0  Logs the routine lines ShelfSync tweaks 1.12.0+ keeps quiet in
         crash.log (Goodreads search fallback, token retries, progress
         retries) while logging is on; they stop by themselves when the
         logging window ends.
  1.1.0  Shared perf core (same block as the other diagnostics): every
         timer from ShelfSync and the tweaks is timed (slow ones logged),
         screen updates and flashes they ask for, the timers they leave
         waiting when the device sleeps, and a once-a-minute perf line with
         Lua memory and isActive() calls. The 0.25 s freeze heartbeat and
         the 60 s memory timer are gone (no-timers rule): while ShelfSync
         is busy, a timer holding the screen 250 ms+ (with its file) or a
         tap 1 s+ is logged instead.
  1.0.7  One line per entry: messages and popups with line breaks are
         joined with " / " (they used to split into untagged lines), and
         the invisible text-direction marks around file paths are removed.
  1.0.6  Shared log rotation cap raised from 256 KB to 2 MB
         (SHARED_MAX_BYTES = 2 * 1024 * 1024), per TK — all 12 diagnostics
         use the identical value.
  1.0.5  Shared log contract v1: tagged lines now go to the shared
         koreader/diagnostics.log (rotation to diagnostics.log.old at
         256 KB) instead of a per-patch log file.
  1.0.4  Spec alignment: date in every timestamp, spec-format start line,
         LOG_NAME as one plain quoted string; memSample no longer keeps its
         60 s chain alive while the device sleeps (parks and resumes on
         wake); mask() also masks token-ish URL query params (?token=,
         &api_key=).
  1.0.0-1.0.3  Earlier drafts (no changelog kept).
```
