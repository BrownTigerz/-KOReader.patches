# Reading Insights Tweaks diagnostic changelog

`debug/2-zz-readinginsights-tweaks-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 2.2.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.0.0  2026-10-04  First release.
  1.1.0  2026-10-08  Tap-to-screen latency, e-ink refresh counts, query and
                     cover-scaling timings, sleep/resume checks (time asleep,
                     timers pending at suspend, sleep card on top), 10-minute
                     session cap, 48-hour auto-expiry.
  1.1.1  2026-10-09  Reports the tall_fit hook (Tweaks 1.1.3).
  1.1.2  2026-10-11  Convention fixes: removed the 4Hz frozen-screen heartbeat
                     (no-timers rule; freeze detection dropped, tap-to-screen
                     latency still catches interaction stalls); timestamps now
                     include the date; startup first line matches the required
                     format; expiry writes one log line per start; touch() is
                     pcall-wrapped so it can never throw past the originals.
  1.1.3  2026-10-11  Shared notification contract v1: the two status notes
                     (startup logging note, expiry delete-me note) resolve
                     style through Network Tweaks' note, then ReadMastery's,
                     then the default Notification widget.
  1.1.4  2026-10-11  Shared log contract v1: all lines now go to the shared
                     koreader/diagnostics.log (tagged "readinginsights-tweaks",
                     256 KB rotation to diagnostics.log.old) instead of the
                     patch's own ri-tweaks-diagnostics.log; line content and
                     all gating unchanged.
  1.1.5  2026-10-12  Shared-log rotation cap raised from 256 KB to 2 MB
                     (TK-approved; identical cap across all diagnostics).
  2.0.0  2026-10-16  For Tweaks 2.0.0: dropped the streak calendar grid/tap and
                     sleep card watchers (those features were removed); hook
                     report lists book_header and stats_calendar only; the
                     suspend check reads Reading Insights 8's sleep screen
                     field (_screensaver_widgets, falls back to the old name).
  2.0.1  2026-10-22  One line per entry: messages and popups with line breaks
                     are joined with " / " (they used to split into untagged
                     lines), and the invisible text-direction marks around
                     file paths are removed. Header reads "Version" like the
                     other diagnostics.
  2.1.0  2026-10-23  Shared perf core (the same block as the other
                     diagnostics): slow timers, flashes and timers left
                     waiting at sleep from Reading Insights Tweaks and
                     Reading Insights, plus a once-a-minute perf line while
                     a session is open. The 48 hours now start per version
                     (kept in readinginsights-tweaks-diagnostics.state; the
                     old setting is removed), so an update isn't already
                     expired when it arrives.
  2.1.1  2026-10-23  "db open ... (open now: N)" only counts connections whose
                     close it can actually see. On this KOReader a connection
                     doesn't take the close watcher, so the count only ever
                     went up (52 after a few minutes) and looked like a leak.
                     Those opens now say "(closes can't be watched here)" and
                     the suspend line says so instead of a number.
  2.1.2  2026-10-27  Wording pass (TK-approved): plainer Perf line description;
                     no behavior change.
  2.2.0  2026-11-14  Logging time and stop-after can be set in Add-ons ›
                    Debugging (for all diagnostics or this one), and End
                    Logging Now stops this log until the next start (debug
                    timing contract v1). Defaults unchanged.
```
