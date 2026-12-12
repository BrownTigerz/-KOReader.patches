# Reading Log Tweaks diagnostic changelog

`debug/2-zz-readinglog-tweaks-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.2.2 (2026-12-12)

- The first-run line says when it started ("started Dec 12 12:51 PM"); it printed the raw clock number labelled "# started".

## Earlier (from the file)

```
  1.2.1 - Real memory (KOReader's and the device's free, not only Lua's) in
          the once-a-minute line and the window summary.
  1.2.0 - Logging time and stop-after can be set in Add-ons › Debugging (for
          all diagnostics or this one), and End Logging Now stops this log
          until the next start (debug timing contract v1). Defaults unchanged.
  1.1.5 - This year's finished books, once per window (the first time Year
          in covers is drawn): finish day, reading days in the statistics
          (and how many on or before the finish day), on the device or not,
          and the total shown. For "Nothing finished this year yet" next to
          "5 finished".
  1.1.4 - Lighter: one line before each of the Activity card's drawing
          steps and no shape or text lines, so it paints at close to normal
          speed (1.1.3 slowed it so much the crash stopped coming).
  1.1.3 - The Activity card in Dark Academia, one drawing step at a time:
          each step with where in Reading Log's code it was asked for, and
          inside a Dark Academia step each shape and text it paints (text:
          where, on how big an image, colour ink, whether it was freed).
          For the Pocket watch crash.
  1.1.2 - Dark Academia step by step: while it's on, each card's build
          and each card's paint is logged as it starts and ends ("A:"
          lines). After a crash, the last start with no end names the card.
  1.1.1 - Colours: each style change logs your theme and both accents
          before and after, and a theme or accent changed any other way is
          logged with what changed it. The window snapshot shows them too.
  1.1.0 - Crash hunt: logs drawing that reaches past its canvas, each big
          canvas (the Dashboard) painted onto the screen image (and when
          it's done), pixels Reading Log caught past the edge, where a
          downloaded style draws the tab bar, and every style change. Lines
          are written straight away, so the last ones before a crash stay.
          The window snapshot adds the style, Move Tab Row and Change Style
          Each Month.
  1.0.1 - Logs each card's source (Stock / BookOrbit / Both), Switch Cards
          By and the paired cards (Reading Log Tweaks 2.8.0).
  1.0.0 - First version.
```
