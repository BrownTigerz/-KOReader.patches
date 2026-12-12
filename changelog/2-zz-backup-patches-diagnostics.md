# Backup Patches diagnostic changelog

`debug/2-zz-backup-patches-diagnostics.lua`, newest first. Everything before 1.4.2 was moved here unchanged from the file on Dec 12, 2026.

## 1.4.2 (2026-12-12)

- "logging until" shows the date too when the time is on another day (a 12 h or 24 h Logging Time read like it ended earlier today).
- The changelog moved to this file.

## 1.4.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Before 1.4.1 (from the file)

```
  1.4.0  Logging time and stop-after can be set in Add-ons › Debugging (for
         all diagnostics or this one), and End Logging Now stops this log
         until the next start (debug timing contract v1). Defaults unchanged.
  1.3.2  A restore logged "TIMER scheduled by Patch Backup & Restore
         (unexpected)", but the timer was the diagnostic's own restore
         post-check (it runs inside the patch's safety backup, so the
         patch was on the stack). The post-check now goes straight to
         KOReader's scheduler, past the watch.
         Timers are put on whoever called the scheduler directly: Network
         Tweaks' connect timer (run while the updater turns Wi-Fi on) was
         put on Patch Backup & Restore. The patch's own one (the updater's
         60 s Wi-Fi timeout) is logged as a plain line with where it came
         from, not "unexpected" plus a stack.
  1.3.1  The startup targets list skipped targets that back up a file
         instead of settings (ReadMastery Notify / Quests, ShelfSync
         Tweaks): they're listed now with how many of their files exist.
  1.3.0  Shared perf core (the same block as the other diagnostics): Patch
         Backup & Restore timers that hold the screen 80 ms+, flashes it
         asks for, timers left waiting at sleep, and a once-a-minute perf
         line, inside the 15-minute window. The 3 days now start per
         version (the state file keeps the version), so an update isn't
         already expired when it arrives.
  1.2.1  One line per entry: messages and popups with line breaks are
         joined with " / " (they used to split into untagged lines), and
         the invisible text-direction marks around file paths are removed.
  1.2.0  Diagnostics standard: the "started" banner is the first line of
         every start (it came 5 s in, after other lines). No timers of its
         own: the startup report runs on the first pass of the main loop,
         and the closing summary is written when the window ends, by the
         first hooked event after it, instead of a 15-minute timer that sat
         in KOReader's queue. An updater run no longer reopens logging after
         the window has closed. Every hook runs its own checks inside
         pcall, so an error in the diagnostic can't stop a backup, restore
         or tap, and every original's results are returned in full. When
         a device backup can't be reopened for checking, the reader's error
         is logged (since 1.1.1 it always showed "(nil)").
  1.1.6  Updater tracing: receives the _G.__backup_updater_trace events
         the patch emits (2.2.2+) and logs them as tagged lines —
         manifest fetch, per-patch compare decisions, Wi-Fi on/off,
         downloads, install locations, restart prompt. An updater run
         extends the logging window like a backup does.
  1.1.5  Shared-log rotation cap raised from 256 KB to 2 MB
         (SHARED_MAX_BYTES = 2 * 1024 * 1024), matching all 12 diagnostics.
  1.1.4  Restore coverage: after a per-target restore, logs icon paths
         before → after, how many the remap repointed, and which are still
         missing (remapTarget's return is discarded by the patch, so a
         no-op remap was invisible). After a device restore, same per
         target, plus every login token the kept-logic should have
         re-inserted is verified present.
  1.1.3  Shared log contract v1: tagged lines go to koreader/diagnostics.log
         (rotated at 2 MB to diagnostics.log.old) instead of the file's own
         log file. The "+N.Ns since start" offset on each line is unchanged.
  1.1.2  The startup note uses the shared notification contract v1
         (Network Tweaks' note, then ReadMastery's, then the plain
         KOReader note).
  1.1.1  Log lines carry the full date stamp ("%Y-%m-%d %I:%M:%S %p") and
         the startup banner reads "<name> diagnostics <version> started",
         per the diagnostics conventions. The device-backup check logs the
         reader's error reason when the backup can't be opened. The wake-up
         line is no longer written after the logging window ends.
  1.1.0  Stops logging as soon as it's switched off (file moved out of
         patches/), not at the next restart. File work, timers and notes
         are only credited to Patch Backup & Restore when its own code
         does them: work by other plugins while it's in the call chain
         (plugin loading, menu building) is no longer counted. That's
         where the "patch deleted plugins/bookends.koplugin/..." lines
         came from.
  1.0.0  First version.
```
