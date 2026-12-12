# SimpleUI diagnostic changelog

`debug/2-zz-simpleui-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 2.16.1 (2026-12-12)

- Also finds SimpleUI 3.2's module registry (renamed file). Fixed a crash on a home-screen swipe with SimpleUI 3.2 (the swipe trace was cleared mid-swipe).
- Real memory (KOReader's and the device's free, not only Lua's) in the start-up line (what each plugin added while it started), the once-a-minute line, at sleep / wake, when a full screen, menu or window opens or closes, and 3 s after it closes (what it gave back).

## Earlier (from the file)

```
  2.16.1 Also finds SimpleUI 3.2's module registry (renamed file). Fixed a crash on
         a home-screen swipe with SimpleUI 3.2 (the swipe trace was cleared mid-swipe).
  2.16.1 Real memory (KOReader's and the device's free, not only Lua's) in the
         start-up line (what each plugin added while it started), the
         once-a-minute line, at sleep / wake, when a full screen, menu or
         window opens or closes, and 3 s after it closes (what it gave back)
  2.16.0 Logging time and stop-after can be set in Add-ons › Debugging (for
         all diagnostics or this one), and End Logging Now stops this log
         until the next start (debug timing contract v1). Defaults unchanged.
  2.15.0 Waits: a call that holds the screen 500 ms or more while it waits
         (a network request, a background task the screen waits for, a
         network check, BookOrbit's cover or file downloads, its on-device
         lookup) gets a line with who called it and the window on top:
         "wait: background task 60010 ms from patches/2-simpleui-sidepanel.
         lua:1846 | on top: homescreen". To find what froze the side panel
         for 60 s after a swipe (11-11). Only while logging.
  2.14.1 FLASH "by": a patch's pass-through wrapper of UIManager show /
         close / setDirty is skipped, so the line names who really asked
         (the side panel's own open and close flashes were put down to
         2-bookorbit-tweaks.lua, which only wraps show and close).
  2.14.0 Drawing time, part by part, for SimpleUI home and the side
         panel. A paint of 80 ms+ gets a line: "draw: SimpleUI home
         painted in 310 ms (module coverdeck 1 = 120 ms, covers 9 = 90
         ms, text 40 = 50 ms, module critter 1 = 30 ms, rest 20 ms)".
         Each home module's build of 80 ms+ is logged ("draw: built home
         module currently in 140 ms"), and the side panel's build from
         the swipe or tap to the panel showing. Per-minute summary adds
         paint and build totals.
  2.13.0 Slow taps and swipes now say who: the window on top and the
         patch or plugin it comes from, plus any BookOrbit server calls
         made while it ran and who made them (needs BookOrbit
         diagnostics 1.4.0+). Example: "slow: Gesture swipe handled in
         1300 ms | on top: sui_tbr_panel (2-simpleui-sidepanel.lua) |
         waited on 2 server calls, 1120 ms: BookOrbit GET
         /catalog/books 560 ms from 2-simpleui-sidepanel.lua:830".
  2.12.1 Ghosting check found KOReader's refresh table through the
         patches that wrap the screen redraw (2.12.0 said "not found").
  2.12.0 Ghosting check: every screen update compared with what was on
         screen before it (a 48 x 64 sample grid, as you see it, night
         mode included). A big change (a quarter of the screen or more,
         a fifth of that area changed) shown with a quiet update logs
         "GHOST RISK" with how much changed, how much went dark to light,
         the window and home page, and the unflashed big
         changes in a row; a flash logs "ghost cleared". Per-minute
         summary of risks by window. Home page turns say so.
  2.11.0 Module text colour trace (SimpleUI 3.0 Reading Stats text white):
         the first 2 builds of Reading Stats, and 1 of Quote to compare,
         log every piece of text it makes: the colour SimpleUI asked for,
         the colour it ended up with (after SimpleUI Tweaks), whether the
         Tweaks wrapper ran for it, and the SimpleUI file and line that
         chose the colour. Once per start: Night Mode, SimpleUI's text and
         surface colours, the module files loaded with "stat" in the name,
         and SimpleUI's surface / contrast functions (renamed hooks show
         up here). Expiry now keyed to this diagnostic's version (a new
         version starts a new 3 days).
  2.10.1 Other patches and Reading Log can ask whether it's logging right
         now (package.loaded["simpleui_diagnostics"].on), so they skip
         putting lines together once the 30-minute window has ended.
  2.10.0 Shared perf core: the timer timing (KOReader's timer loop) is now
         the one copy every diagnostic shares, so this and the other
         diagnostics no longer replace each other's. Same lines as before.
  2.9.1  Swipe tracer: page turns are timed to the redraw that shows them
         (Reading Log's page-turn flash is asked during that redraw), and
         empty redraws no longer end the trace. A tap ends the trace (tab
         switches after a swipe aren't counted as its redraws).
  2.9.0  Swipe tracer: home screen swipes and pans, page before/after,
         Reading Log swipe card timing (lift -> rebuilt -> on screen) and
         follow-up redraws (covers/data) within 3 s. Idle while reading.
  2.8.3  Sleep timer list is taken after every plugin has handled sleep, so
         it shows only timers that really stay pending (a plugin that
         cancels its timer on sleep no longer shows up). This patch's own
         timers are left out of the list.
  2.8.2  Reading Log for SimpleUI 1.6.0: expects 34 modules (new cards) and
         checks its 3 new kit files (host, menus, colourtext).
  2.8.1  One line per entry: window names and messages with line breaks
         (e.g. the "Screenshot saved to:" popup) are joined with " / ",
         and the invisible text-direction marks KOReader puts around file
         paths are removed.
  2.8.0  Reading Log for SimpleUI: install and module checks, and the
         plugin's own "readinglog:" lines (builds, taps, refreshes, refresh
         loops, night mode rebuilds) logged through this diagnostic.
         Warnings/errors tagged readinglog or almanac are caught too.
  2.7.7  New Books check also runs on the SimpleUI 2.7.5 release (once at
         start): its library scan's newest books and the newest files on
         disk, with the reason any are left out.
  2.7.6  New Books: logs SimpleUI's newly-added list whenever it changes,
         the newest books its library scan sees, and once per start the
         newest files on disk with the reason SimpleUI leaves any out
         (file type, hidden folder, too deep, scan cap). Books dropped as
         finished are logged too.
  2.7.5  SimpleUI Tweaks' Currently Reading swipe logs through this
         diagnostic ("swipe:" lines), only while it's logging.
  2.7.4  Shared-log rotation cap raised from 256 KB to 2 MB (identical
         value across all 12 diagnostics per TK).
  2.7.3  Night Mode timing fix: the toggle is now detected before the
         repaint runs, so the logged "first redraw after Night Mode
         toggle" is genuinely the first repaint that rendered it. Before,
         the toggle was detected after orig_repaint had already drawn it,
         so the logged time was actually the second repaint.
  2.7.2  Shared log contract v1: all lines now go to the shared
         koreader/diagnostics.log, tagged "[simpleui]"; rotation at
         2 MB (older part kept as diagnostics.log.old). The old
         per-file simpleui-diagnostics.log is no longer written.
  2.7.1  Guarded SimpleUI API reads (keepIconColorsInNight, getIcon) with
         pcall: a throw there ran inside userpatch's unguarded patchfunc
         call and could break SimpleUI's instantiation. Shortcuts Toolbar
         section now logs when the toolbar is loaded but its menu check
         isn't visible to diagnostics.
  2.7.0  Diagnostic standard: 3-day expiry (simpleui-diagnostics.state),
         standard start line.
  2.6.0  White flashes: every flashing e-ink refresh (full / flashui /
         flashpartial) with its area, what was on screen, the code that
         asked for it, and whether KOReader's periodic full refresh turned a
         normal update into a flash. Counted in the summary.
  2.5.0  Slowdown finder: time spent per plugin (each plugin's event
         handlers and start-up), per timer (by the file that set it), per
         input event and per window paint vs. the e-ink screen update; how
         long wake-up takes until the screen is ready; Lua memory. Anything
         slow is logged as it happens, the rest summed up every minute.
  2.4.1  Redraw counts are real now: only passes that actually painted or
         refreshed the screen count. Before, every main-loop pass counted
         while a covered window (e.g. the file browser under SimpleUI home)
         was waiting to be repainted, so the numbers were inflated.
  2.4.0  Who asks for redraws: the per-minute summary lists the code that
         requested the most screen updates (file:line).
  2.3.1  "Close Bookshelf" logs whether a book was actually held (2.3.0's
         label said so every time). Millisecond trace for 4 s after
         Bookshelf closes or a menu opens/closes: every window change and
         redraw, with what's on top. Menus logged. Instant book close read
         from Bookshelf itself.
  2.3.0  30-minute window. Home screen hand-offs (SimpleUI, Bookshelf,
         reader), book close timing, SimpleUI / Bookshelf warnings.
  2.2.0  Series folder checks removed (SimpleUI Tweaks 2.5.0 dropped Series
         folders).
  2.1.1  Series checks now see the file browser open (it was looked up by
         the wrong name, so nothing was logged).
  2.1.0  Series folders checks for SimpleUI Tweaks 2.4.0.
  2.0.0  5-minute logging window. Sleep timers, performance timings, Night
         Mode toggles, tap response, SimpleUI version.
  1.0.0  Tab icons and Shortcuts Toolbar checks.
```
