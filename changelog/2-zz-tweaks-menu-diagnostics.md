# Add-ons menu diagnostic changelog

`debug/2-zz-tweaks-menu-diagnostics.lua`, newest first. Everything before 1.2.2 was moved here unchanged from the file on Dec 12, 2026.

## 1.2.2 (2026-12-12)

- "logging until … (up to …)" shows the date too when a time is on another day.
- The changelog moved to this file.

## 1.2.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Before 1.2.1 (from the file)

```
  1.2.0  2026-11-14  Logging time and stop-after can be set in Add-ons ›
                     Debugging (for all diagnostics or this one), and End
                     Logging Now stops this log until the next start (debug
                     timing contract v1). Defaults unchanged.
  1.1.1  2026-10-30  Finds Add-ons 1.1.0's "Arrange Add-ons" entry as well
                     as the older "Choose what's in Add-ons".
  1.1.0  2026-10-23  Shared perf core (the same block as the other
                     diagnostics): Add-ons timers that hold the screen
                     80 ms+, flashes it asks for, timers left waiting at
                     sleep, and a once-a-minute perf line, inside the
                     logging window. The 3 days now start per version (the
                     .stamp keeps the version), so an update isn't already
                     expired when it arrives.
  1.0.6  2026-10-22  One line per entry: messages and popups with line
                     breaks are joined with " / " (they used to split into
                     untagged lines), and the invisible text-direction
                     marks around file paths are removed.
  1.0.5  2026-10-12  Shared-log rotation cap raised from 256 KB to 2 MB
                      (SHARED_MAX_BYTES = 2 * 1024 * 1024, identical in all
                      12 diagnostics). Per-patch 256 KB write cap unchanged.
  1.0.4  2026-10-11  Correctness walk now descends each tab page (the built
                      menu is an array of tab-content arrays, so the old walk
                      never reached the Add-ons chooser); chooser detection
                      matches the title-case "Choose What's In Add-ons" from
                      Tweaks Menu v1.0.4 as well as the old sentence case.
  1.0.3  2026-10-11  Shared log contract v1: log lines go to the shared
                      koreader/diagnostics.log tagged [tweaks-menu] instead
                      of tweaks-menu-diagnostics.log; per-patch 256 KB write
                      cap kept, the shared file rotates to diagnostics.log.old.
  1.0.2  2026-10-11  Shared notification contract v1: status notes first try
                      Network Tweaks' then ReadMastery's notification style,
                      falling back to the stock notification; nothing is shown
                      over the sleep screen.
  1.0.1  2026-10-11  Spec compliance: date on every log line; first line in
                      the prescribed "started" format; expiry writes one line
                      to the diagnostics log; no scheduleIn — the end-of-window
                      summary is written by the next menu build after the
                      window closes; header documents every pass-through hook;
                      build-timing state saved/restored around re-entrant
                      menu builds.
  1.0.0  2026-10-08  First release.
```
