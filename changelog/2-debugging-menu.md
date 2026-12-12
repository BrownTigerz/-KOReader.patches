# Debugging Menu changelog

## 1.6.1 (2026-12-12)

- Restart Now asks first and names what changes ("2 changes are waiting: BookOrbit on, SimpleUI off").
- Every restart shows "Restarting…" until KOReader closes, from anywhere (KOReader's own Restart, a plugin or patch, a toolbar button, this menu), so a second tap can't land.
- Logging Time gets 12 h and 24 h, for a full-day test.
- OrbitShelf (TK, m79): its Diagnostics is a real switch now, on as well as off (it was "On, Tap To Turn Off"), with its times beside it like the other diagnostics; tap its name for its own page: Logging Time (up to 12 Hours and 1 Day) and Stop After (Follow All, Its Own, or a time), End Its Logging Now, Restart Its Timer. OrbitShelf Translations is a plain on / off switch. Both take effect at once and show only while OrbitShelf is installed. Without the Debugging Menu, OrbitShelf keeps its own 1 hour and 3 days. Restart Timers restarts OrbitShelf's too. The Everything Else diagnostic's row is gone (OrbitShelf's Diagnostics covers it).
- Times read "1 Hour", "2 Hours", "12 Hours" (were "60 min", "120 min", "12 h").
- Debug switch contract v1: a switch may also give `on()`; then the menu shows it as a real switch.
- Test Mode is one switch (TK, m80). Its patch loaded: on and off at once. Not loaded: one question ("Turn on Test Mode?"), the patch moves in and KOReader restarts once, and Test Mode comes up on by itself (Test Mode 1.0.5+). Off: Test Mode's Put Back picker, then the patch goes back to patches/debug/ and one restart question, as before. Was: the Test Mode Patch switch, a restart, then Test Mode's own switch and its Turn On page.
- Faster window: one redraw listed both patch folders about ten times (every group's Turn Off All Debug and Restart Now, each row); the list is now read once and kept for that second, and dropped straight away after any switch, delete or clear (TK's log: 142 folder scans, 1,781 file checks in a few minutes).
- Restart Timers now starts the ShelfSync Tweaks diagnostic over too (it needs diagnostic 1.3.3, which keeps its first run in a state file like the rest).

## 1.6.0 (2026-12-05)

Made over (TK, mockup m52). With OrbitShelf 2.2.17+ it opens in OrbitShelf's settings window, titled Debugging; without it, KOReader's menu with the same groups. Groups A to Z, Help last: **Diagnostics** (All Diagnostics, then each diagnostic as a switch with its times; tap its name for its own page: its switch, Logging Time and Stop After as Follow All / Its Own / a time, End Its Logging Now, where it writes, Clear Its Log (its lines in diagnostics.log and now diagnostics.log.old too, and its own files; restarts its time window), Uninstall This Diagnostic (deletes its patch file and log, asks first); this replaces holding it. Below them the debug switches inside patches and plugins, such as OrbitShelf Diagnostics, each with a tap to turn it off), **Logging** (Logging Time, Stop After, now as pages of choices, End Logging Now, Restart Timers), **Logs** (sizes of the diagnostics log, crash.log and OrbitShelf's logs; Combine Logs, Clear Crash.log, Delete All Logs), **Test Mode** (when its patch is there: the patch's switch and, while it runs, Test Mode's own rows) and **Help**. Turn Off All Debug heads every group, and after "Restart later" **Restart Now** sits under it, saying how many changes wait (TK, m53): switch several, restart once. In KOReader's menu it's always there, greyed while nothing waits. In the window, anything Test Mode asks (switching it off, Put Back) closes the window first so its questions are on top; the Put Back picker still comes before the restart question. Saved settings and times unchanged.

## 1.5.1

Turn Off All Debug also turns off OrbitShelf's Translation Diagnostics (TK). Delete All Logs clears everything (TK): it also empties crash.log and takes OrbitShelf's logs folder (settings/orbitshelf/logs/: its translations.log and diagnostics.state, which OrbitShelf 2.2.17 moved there); version.log is still kept. Switching the Test Mode patch off (its switch, or Turn Off All Debug › Turn Off Test Mode Too) waits for Test Mode 1.0.3's Put Back picker: the patch goes off, and the restart is asked, only after Put Back or Keep Everything. Closing the picker with ✕ leaves the patch on. Before, the picker and the restart question came up together, and restarting lost the picker with the patch already off. Older Test Mode: as before.

## 1.5.0

Logging Time and Stop After for all diagnostics (Each Its Own, or 5 / 15 / 30 / 60 / 120 min; 1 / 3 / 7 days), and per diagnostic (hold it: Follow All, Its Own, or a time). Each diagnostic row shows its times. End Logging Now stops their logging straight away (also one by one, and Turn Off All Debug does it too); Restart Timers starts their windows again without deleting logs. The diagnostics read the times at start (debug timing contract v1, diagnostics updated with it); nothing set = their own times, as before. Lighter start: it only lists the patch folders at start (each diagnostic file is read when the menu opens, not at every start).

## 1.4.5

Pill Colour Trace is no longer a switch here: BookOrbit Tweaks 2.15.18 moved it into the BookOrbit diagnostic, which Turn Off All Debug already switches off. A Pill Colour Trace setting left saved by an older BookOrbit Tweaks no longer counts as "on".

## 1.4.4

Test Mode's menu (on/off, Reset Test Books) sits at the top while the Test Mode patch is running (Test Mode 1.0.2 moves it here from Add-ons); not there when the patch is off. Turn Off All Debug always asks to restart when it switched a patch off (it said "restart to apply" after the first time), and after the Test Mode question closes.

## 1.4.3

Test Mode is now a patch switch like the diagnostics, in its own section at the bottom: the checkbox moves 2-zz-test-mode.lua between patches/ and patches/debug/ (applies after a restart). Its own menu is no longer copied in here (1.4.1). Turn Off All Debug with that patch on asks whether to switch it off too; yes also turns Test Mode itself off first (its Reset Test Books question comes up).

## 1.4.2

Turn Off All Debug with Test Mode on asks first: Turn Off Test Mode Too (everything off; Test Mode then offers to reset its books) or Keep Test Mode (debug off, Test Mode stays on). Test Mode off: no question. The item says when Test Mode is on.

## 1.4.1

Test Mode (2-zz-test-mode.lua) shows in its own section at the bottom, the same menu as in Add-ons. Turn Off All Debug leaves it alone.

## 1.4.0

Turn Off All Debug at the top: switches every diagnostic off and the debug switches inside patches and plugins (Pill Colour Trace, OrbitShelf Diagnostics, and any patch that registers one). Shows how many are on; one note says what went off.

## 1.3.6

Wording only, no behavior change: "Combine Logs" (was "Combine Crash And Diagnostics Log For Review"), "No diagnostics found" (was "No Diagnostics Found In Patches/"), and plainer notifications ("Diagnostics change on restart", "has only crash.log", "log and state files", "switched off on next restart").

## 1.3.5

1.3.4 only reached Delete Log on one diagnostic: Delete All Logs gathers its own list and still skipped those files (the log after Delete All Logs showed none of them deleted). It now takes every file each diagnostic owns, the same list Delete Log uses.

## 1.3.4

Delete All Logs (and Delete Log on one diagnostic) now also take the files a diagnostic names after itself, not only after its log: sleepscreen-banner-diagnostics.log.firstload, tweaks-menu- diagnostics.stamp, readmastery-diagnostics-meta.lua. Since those diagnostics moved to the shared log, nothing pointed at them, so they were left behind and their time windows never restarted (the Sleep Screen Banner diagnostic stayed expired after Delete All Logs).

## 1.3.3

Menu items use title case (first letter of every word capitalized).

## 1.3.2

Combine moved to the very bottom of the menu and renamed to "Combine Crash And Diagnostics Log For Review" so its purpose is obvious.

## 1.3.1

Delete all logs now removes every .log except version.log and crash.log, plus state files (including orphaned .state files from removed patches); Clear crash.log stays separate.

## 1.3.0

Shared log contract v1: diagnostics write tagged lines to one shared koreader/diagnostics.log instead of individual files. The menu shows the shared log once, Combine includes it once, hold -> Delete log filters one diagnostic's lines out by tag. State files still found per diagnostic so Delete all logs restarts time windows.

## 1.2.3

"All on" / "All off" merged into a single toggle (any off -> all on, all on -> all off).

## 1.2.2

Status notes go through the shared notification contract v1 (Network Tweaks / ReadMastery style when installed, stock popup otherwise). Menus and dialogs untouched.

## 1.2.1

Combine logs scans the patch list once (was twice). Header version corrected (was stale at 1.0.0).

## 1.2.0

Hold a diagnostic to delete its log, or its log and patch.

## 1.1.0

Off diagnostics live in patches/debug/ instead of being renamed.

## 1.0.0

First version.
