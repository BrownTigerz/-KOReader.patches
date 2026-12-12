# ReadMastery diagnostic changelog

`debug/2-zz-readmastery-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.2.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.2.0 (2026-11-14) - Logging time and stop-after can be set in Add-ons ›
                       Debugging (for all diagnostics or this one), and End
                       Logging Now stops this log until the next start (debug
                       timing contract v1). Defaults unchanged.
  1.1.0 (2026-10-22) - Expiry is counted per version: a new version of
                       this file starts a fresh 10 days (a new version
                       found the old stamp past its limit and never
                       hooked anything). Shared perf core (same block as the other
                       diagnostics): every timer from the ReadMastery
                       plugin and both patches timed (one that holds the
                       screen 80 ms+ is named, with file and line), the
                       screen updates and flashes they ask for, timers
                       left waiting when the device sleeps, their
                       warnings and errors, and a once-a-minute perf
                       line with Lua memory (only when they did
                       something that minute).
  1.0.9 (2026-10-22) - One line per entry: messages and popups with line
                       breaks are joined with " / " (they used to split
                       into untagged lines), and the invisible text-
                       direction marks around file paths are removed.
  1.0.8 (2026-10-18) - Your own log caught this one too: the page-turn
    ledger never fired - zero "page turn" lines across a whole session
    of visibly active reading (addXP source=pages firing repeatedly).
    Checked against KOReader's own frontend source: onGotoPageRel is
    paging-only and even ReaderPaging skips it in favor of
    onScrollPageRel whenever page_scroll is on; ReaderRolling (the
    default continuous-scroll view most EPUBs open in) has no
    onGotoPageRel at all. Replaced the hook with onGotoViewRel on BOTH
    ReaderPaging and ReaderRolling - the one dispatch point every
    swipe/pan/key turn actually goes through on either controller.
    onGotoPage (absolute jumps) now hooked on both for the same reason.
    Second bug the same log caught: the suspend/resume hook targeted
    ReaderUI, which has no onSuspend/onResume at all (every start hit
    "not found" for both, then still logged "hooked" anyway - the
    final log line was unconditional). Those handlers actually live on
    ReaderDeviceStatus; re-pointed the hook there and made the final
    "hooked" line conditional on something actually being wrapped.
  1.0.7 (2026-10-12) - Raised the shared-log rotation cap from 256 KB
    to 2 MB (SHARED_MAX_BYTES = 2 * 1024 * 1024, identical value across
    all 12 diagnostics so rotation behavior stays consistent).
  1.0.6 (2026-10-12) - Long watch for XP tuning: active window 30 min ->
    5 days per start, hard expiry 3 -> 10 days. New page-turn ledger:
    every relative turn logged with direction (back/fwd) via
    ReaderPaging.onGotoPageRel plus absolute jumps, so a back-and-forth
    re-read can be matched against the addXP lines - a backward turn
    that still mints XP is the "extra XP when not needed" signal. New
    dictionary ledger: every word lookup logged via
    ReaderDictionary.onLookupWord for the same reason.
  1.0.5 (2026-10-11) - Fixed hookPageUpdateTiming's handler check:
    plugin on* handlers are HandlerSandbox tables (not plain
    functions) in current KOReader - the bare type() check logged a
    false "not found" and never installed the timing hook when the
    quest patch wasn't also present to re-wrap it as a plain function
    first. Now uses the isCallable pattern (functions or tables with
    a callable __call metamethod), same as the Reading Insights
    patch.
  1.0.4 (2026-10-11) - Shared log contract v1: all diagnostic lines are
    now appended as [readmastery]-tagged lines to the shared
    koreader/diagnostics.log (rotation at 2 MB, older part kept as
    diagnostics.log.old) instead of this patch's own
    readmastery-diagnostics.log; only the log-writing mechanics changed,
    all gating and call sites are untouched.
  1.0.3 (2026-10-11) - Review nits fixed: wrap() in the Full-style
    notifications hook now logs when a method is missing instead of
    skipping silently; the "hooked ReadMasteryNotify bridge" line only
    prints when at least one bridge function was actually wrapped;
    ReaderUI.onSuspend/onResume absence now logs a line instead of
    staying quiet (symmetric with the require-failure line).
  1.0.2 (2026-10-10) - Brought in line with the house diagnostics-patch
    standard: added the missing 30-minute active-logging window after
    each start (every hook now goes idle - still called, just stops
    writing - once the window closes, instead of logging for the whole
    multi-day expiry period); shrank the hard calendar expiry from 7
    days to 3 (the standard's 1-3 day range); timestamps now include
    the date, not just the time; the start-of-log line now reads
    "readmastery diagnostics <version> started (...)"; the one-time
    notification now states how long it'll log for; log() itself is
    now pcall-wrapped end to end, not just the string.format call.
  1.0.1 (2026-10-09) - Your own log caught this: addXP and ui/notifications
    failed to hook ("module not found"), and AchievementsView failed
    silently with no log line at all. Cause: those three did
    pcall(require, "readmasterycore" / "ui/notifications" /
    "ui/achievements_view") at file-load time, before ReadMastery's own
    main.lua has required them - same class of mistake as the "main" vs
    registerPatchPluginFunc fix already applied to the page-update timing
    hook, just not carried over to these three. All three now deferred
    into registerPatchPluginFunc callbacks like the timing hook, and the
    AchievementsView one now logs a failure line instead of going quiet.
  1.0.0 (2026-10-02) - First release.
```
