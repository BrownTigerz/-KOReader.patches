# Network Tweaks diagnostic changelog

`debug/2-zz-network-tweaks-diagnostics.lua`, newest first. Everything before 1.5.2 was moved here unchanged from the file on Dec 12, 2026.

## 1.5.2 (2026-12-12)

- "(until …)" shows the date too when the time is on another day.
- The changelog moved to this file.

## 1.5.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Before 1.5.1 (from the file)

```
  1.5.0 - Logging time and stop-after can be set in Add-ons › Debugging (for
          all diagnostics or this one), and End Logging Now stops this log
          until the next start (debug timing contract v1). Defaults unchanged.
  1.4.0 - Logs the routine lines Network Tweaks 1.13.0+ keeps out of
          crash.log (Wi-Fi, SSH, Calibre, network list events) while
          logging is on; they stop by themselves when the logging window
          ends.
  1.3.1 - Sleep breakdown: while KOReader hands out the sleep event,
          every plugin's sleep handler is timed and the slow ones are
          logged by name ("sleep: storefront 412 ms (main.lua:11464)"),
          with the time no handler accounts for. Every full garbage
          collection during it is timed and named by caller too, so the
          Storefront sleep fix in Network Tweaks can be checked directly
          (a skipped one shows as "skipped", one that ran with its time).
          Handlers only show when KOReader reaches them through its
          widgets; Storefront's own sleep hooks don't, its clean-ups do. Nothing is wrapped outside that moment.
          24h expiry now keyed to this diagnostic's version, like the
          others (a new version starts a new 24h; copying the same file
          again doesn't).
  1.3.0 - Shared perf core (same block as the other diagnostics):
          every Network Tweaks timer timed (slow ones named with file and
          line), screen updates and flashes it asks for, timers it leaves
          waiting when the device sleeps, its warnings and errors, and a
          once-a-minute perf line with Lua memory. During a test (network
          list, sleep, wake), a timer holding the screen 250 ms+ or a tap
          1 s+ is logged, whoever's.
  1.2.5 - One line per entry: messages and popups with line breaks are
          joined with " / " (they used to split into untagged lines), and
          the invisible text-direction marks around file paths are
          removed.
  1.2.4 - Shared-log rotation cap raised 256 KB -> 2 MB
          (SHARED_MAX_BYTES = 2 * 1024 * 1024, identical across all
          diagnostics per TK).
  1.2.3 - Adopted the shared log contract v1: lines now go to the shared
          koreader/diagnostics.log (tag [network-tweaks]) instead of the
          file's own network-tweaks-diagnostics.log. Rotation (2 MB,
          .old) moved with it. Per-line +Nms offset kept on the content.
  1.2.2 - Removed the 0.25s frozen-screen heartbeat (banned by the
          no-timers rule); slow redraws are still timed from the
          repaint hook. Fixed inside() never matching full-width
          (x=0) banners. Suspend/wake/list-opener/NetworkMgr wrappers
          now pcall their own logging, so a diagnostic error can never
          break the original. Log lines carry the full date
          (%Y-%m-%d %I:%M:%S %p). First line per start matches the
          contract format; after expiry one line is written per start
          and no note is shown. Expiry stamp moved to
          network-tweaks-diagnostics.state (the old reader-settings
          key is deleted on upgrade). Startup note uses the shared
          Network Tweaks note style when Network Tweaks is present.
          readAllEvents now preserves all of the original's return
          values, like every other wrapper.
  1.2.1 - Previous version (reviewed 2026-10-11).
```
