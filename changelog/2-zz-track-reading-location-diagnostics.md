# Track Reading Location diagnostic changelog

`debug/2-zz-track-reading-location-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.3.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.3.0 - Logging time and stop-after can be set in Add-ons › Debugging (for
          all diagnostics or this one), and End Logging Now stops this log
          until the next start (debug timing contract v1). Defaults unchanged.
  1.2.1 - No timer of its own any more: the 5-day watch ends on the
          wall clock, checked whenever something happens (the old 5-day
          awake-minutes timer sat in KOReader's timer list and showed as
          "1 Track Reading Location timers still waiting (!)" at every
          sleep - it was this file's, not the tracker's). The mark gesture
          after the watch is up still re-opens it for another 5 days.
  1.2.0 - Shared perf core (same block as the other diagnostics), for the
          whole 5-day watch: a Track Reading Location timer that holds the
          screen 80 ms+, a flash it asks for, a timer of its own left
          waiting when the device sleeps (the auto-dismiss timer
          included), and its warnings each open a window like any other
          anomaly. While a window is open, a once-a-minute perf line
          (its timers, screen updates, flashes, Lua memory). Outside a
          window nothing extra is written.
  1.1.7 - One line per entry: messages and popups with line breaks are
          joined with " / " (they used to split into untagged lines), and
          the invisible text-direction marks around file paths are
          removed.
  1.1.6 - Shared-log rotation cap raised 256 KB -> 2 MB
          (SHARED_MAX_BYTES = 2 * 1024 * 1024, identical across all 12
          diagnostics).
  1.1.5 - Long watch: active window 30 awake-min -> 5 wall-clock days
          from first run (WATCH_DAYS; hooks go idle after), per-start
          awake-minutes backstop raised to 5 days, hard expiry 3 -> 10
          days (CAP_DAYS). For tracking location behavior across many
          real reading sessions.
  1.1.4 - Menu-injection check (HIGH from the diagnostics coverage audit):
          hooks ReaderLink.addToMainMenu and verifies the tracker's
          "Reading Location" group entry actually landed in menu_items with
          its 3 rows, and that reader_menu_order.navi contains the key.
          Previously only the Dispatcher handlers were hooked, which exist
          even when the menu hook silently fails (readermenu.lua wraps every
          addToMainMenu call in pcall).
  1.1.3 - Shared log contract v1: writes tagged lines to the shared
          koreader/diagnostics.log (tag [track-reading-location]) instead of
          its own file, with the 2 MB rotation now applied to the shared
          file. The old individual LOG const is gone.
  1.1.2 - Follows the Debugging-menu diagnostics contract:
          - no more 250ms poll loop. The auto-dismiss firing is caught by
            wrapping the scheduled dismiss action (unschedule calls are
            translated so cancelling the timer still removes the wrapper);
            the frozen-screen detector is gone - the contract forbids
            heartbeats. Screen set-up is sampled at hooked events instead.
          - the 3-day cap is checked before anything is hooked: after expiry
            this file writes one line to the log and returns.
          - first line per start is the contract banner; every timestamp now
            includes the date (os.date("%Y-%m-%d %I:%M:%S %p")).
          - the first-run stamp lives in
            track-reading-location-diagnostics.state (the old
            G_reader_settings key is deleted on load).
          - suspend goes through the window system instead of writing
            straight to disk.
  1.1.1 - timer_set_at local moved above the onSuspend hook; zonesAhead
          pcall-wrapped in onTap; gs_range.rate zones skipped; the
          VERSION-keyed stamp restarts the 3-day cap for a new version.
  1.1.0 - Also logged: the screen set-up at the start of every window (night
          mode, rotation, touch / reading-order inversion, footer), a line
          whenever night mode or rotation changes, sleep and wake (how long
          the device slept and what the auto-dismiss timer did across it),
          which touch zones sit in front of the popup when a tap misses it,
          memory use, and how much time this patch itself uses.
```
