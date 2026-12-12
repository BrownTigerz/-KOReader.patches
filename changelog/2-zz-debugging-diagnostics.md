# Debugging Menu diagnostic changelog

`debug/2-zz-debugging-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.3.3 (2026-12-12)

- Test Mode's patch is the Debugging menu's own to move: its moves no longer show as "UNEXPECTED move (not a diagnostic patch)", and at start-up it reads "Test Mode patch in patches/debug/: off (Debugging › Test Mode turns it on)" instead of a flagged "not a diagnostic" line (TK, Dec 12).

## 1.3.2 (2026-12-06)

- Logs who asked for each restart (the file and line that called it) and whether the "Restarting…" note showed, for the Debugging Menu 1.6.1 restart work.

## 1.3.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.3.0 (2026-11-14) - Logging time and stop-after can be set in Add-ons ›
                       Debugging (for all diagnostics or this one), and End
                       Logging Now stops this log until the next start (debug
                       timing contract v1). Defaults unchanged.
  1.2.1 (2026-10-23) - Same rule as Debugging menu 1.3.4: files named after
                       a diagnostic itself (.log.firstload, .stamp, -meta.lua)
                       belong to it, so they're no longer flagged ORPHAN and
                       its delete checks expect them to go.
  1.2.0 (2026-10-23) - Shared perf core (the same block as the other
                       diagnostics): Debugging menu timers that hold the
                       screen 80 ms+, flashes it asks for, timers left
                       waiting at sleep, and a once-a-minute perf line,
                       inside the 15-minute window, in this log. The 24
                       hours now start per version (the state file keeps
                       the version), so an update isn't already expired
                       when it arrives.
  1.1.8 (2026-10-22) - One line per entry: messages and popups with line
                       breaks are joined with " / " (they used to split
                       into untagged lines), and the invisible text-
                       direction marks around file paths are removed.
  1.1.7  Fix: sourceStates() was called inside collect() before its local
         declaration, hitting a nil global ("attempt to call a nil value")
         and killing the diagnostics inventory + delete-safety checks.
         Forward-declared now.
  1.1.6  Log cap 256 KB -> 2 MB (shared-log headroom for all-on runs).
  1.1.5  Orphaned diagnostic .state deletes are legitimate now (menu
         sweeps them) — no longer flagged.
  1.1.4  Delete all logs now removes any .log except version.log/crash.log:
         no longer flags those deletes as unexpected; state files count as
         owned; orphan note reworded.
  1.1.3  Shared log contract v1: the menu rewriting diagnostics.log (tag
         filtering) is a recognized write, not unexpected; Combine check
         counts the shared log once; identical log prefixes no longer flag
         as overlaps.
  1.1.2  The one status note goes through the shared notification
         contract v1 (Network Tweaks / ReadMastery style when installed,
         stock popup otherwise).
  1.1.1  Wraps lfs.mkdir too (the menu creates patches/debug/ on the first
         switch-off); the ownership scan is cached across a delete burst;
         start-up line uses Device.screen.night_mode (Device.night_mode
         was a dead argument).
  1.1.0  Diagnostic standard: 15-minute window from start-up (was 5 minutes
         from the first menu open), 24h expiry kept in
         debugging-diagnostics.state with one line per start once expired,
         no timers of its own, date + 12-hour time on every line, standard
         start line, one note per start, own logging can't break the menu.
  1.0.0  First version.
```
