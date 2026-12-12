# Sleep Screen Banner diagnostic changelog

`debug/2-zz-sleepscreen-banner-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.2.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
1.2.0 - Logging time and stop-after can be set in Add-ons › Debugging (for all
        diagnostics or this one), and End Logging Now stops this log until the
        next start (debug timing contract v1). Defaults unchanged.
1.1.0 - The 0.25 s heartbeat is gone: it was a timer of its own running
        for a minute after every sleep and wake. The shared perf core
        (the same block as the other diagnostics) does the job without
        one: in the minute after a sleep or wake it logs any timer that
        holds the screen 250 ms+ and any tap or event that takes 1 s+,
        plus the banner patch's own timers 80 ms+, flashes it asks for,
        timers left waiting at sleep, and a perf line once a minute when
        it did anything. The 60 minutes now start per version (the marker
        keeps the version), so an update isn't already expired.
1.0.8 - One line per entry: messages and popups with line breaks are
        joined with " / " (they used to split into untagged lines), and
        the invisible text-direction marks around file paths are removed.
1.0.7 - shared-log rotation cap raised from 256 KB to 2 MB (identical
         value across all diagnostics per contract)
1.0.6 - count eligible highlights from the open book's live annotations
         (like the banner patch) instead of only the sidecar on disk;
         ALLOWED_HL_STYLES / FALLBACK_QUOTES_PATH now read live from the
         banner patch's exposed settings instead of hardcoded copies
1.0.5 - NOT FOUND message-container log line now says the sleep-screen
         message is disabled when that's the case, instead of warning about
         a layout change on every sleep
1.0.4 - shared log contract v1: tagged lines now go to
         koreader/diagnostics.log (tag: sleepscreen-banner, rotation at
         2 MB keeps diagnostics.log.old); the individual
         sleepscreen-banner-diagnostics.log file is retired
1.0.3 - status notification now goes through the shared notification
         contract v1 (Network Tweaks style > ReadMastery style > default)
1.0.2 - log timestamps now include the date (per diagnostics standard);
         start line matches the standard format;
         highlight-eligibility check is pcall-wrapped so a failure can't
         break the sleep screen; an unwritable first-load marker now fails
         closed (expired) instead of installing hooks forever; TTL
         comparison is >= instead of >
1.0.1 - heartbeat now pauses on Suspend and restarts on Resume, so the
         time the device spends asleep no longer gets logged as a false
         "SCREEN FROZEN"; Suspend/Resume are logged so you can line them
         up with everything else; the tap-watch window re-opens on Resume
         (before, a sleep longer than 60s closed it, so the wake tap was
         never logged)
1.0.0 - baseline
```
