# BookOrbit diagnostic changelog

`debug/2-zz-bookorbit-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.6.2 (2026-12-12)

- Real memory (KOReader's and the device's free, not only Lua's) in the once-a-minute line, at sleep / wake, when BookOrbit opens and closes, and 3 s after it closes (what it gave back).

## Earlier (from the file)

```
  1.6.2 Real memory (KOReader's and the device's free, not only Lua's) in the
        once-a-minute line, at sleep / wake, when BookOrbit opens and closes,
        and 3 s after it closes (what it gave back)
  1.6.1 A hooked BookOrbit call hands back every result again, error codes included
        (with the diagnostic on, a 403 or 401 came back empty).
  1.6.0 Logging time and stop-after can be set in Add-ons › Debugging (for all
        diagnostics or this one), and End Logging Now stops this log until the
        next start (debug timing contract v1). Defaults unchanged.
  1.5.4 The Continue Reading card check (1.5.2/1.5.3) is gone: the night
        colour is confirmed fixed (BookOrbit Tweaks 2.15.17). New: Action
        Colours trace, moved here from BookOrbit Tweaks' Pill Colour Trace
        setting (2.15.18): while this diagnostic is logging, every pill and
        circle colour match and near-miss goes to diagnostics.log.
  1.5.3 Fix: 1.5.2 crashed KOReader when the Continue Reading card drew in
        night mode (it compared a colour with nil, which KOReader's colour
        objects don't allow). The card check now also covers day mode (first
        3 draws in each), and says which mode the card was built in, so a
        card left over from before a day/night switch shows.
  1.5.2 Continue Reading card at night: the first 3 night-mode draws of the
        dashboard's Continue Reading card log who built it (BookOrbit, or
        BookOrbit Tweaks' Keep Continue Reading Colour At Night), the colour
        just after it was drawn at the card's bottom middle, whether that was
        the screen itself, and the same screen spot 1.5 s later, so a later
        paint over it shows.
  1.5.1 Build totals count a dashboard page built inside a catalog page
        once (they were added twice); its line says "(inside the one
        below)".
  1.5.0 Drawing time. Every BookOrbit catalog paint of 80 ms or more gets
        a line splitting it by part: "draw: BookOrbit painted in 420 ms
        (covers 12 = 310 ms, tile hero 1 = 40 ms, art 3 = 20 ms, rest 50
        ms)". Covers, catalog cover images, art (pets, decor), snapshots
        and each dashboard tile type are counted on their own (a cover
        inside a tile counts once, as a cover). Building the screen is
        timed too ("draw: built dashboard page in 190 ms"), and the
        once-a-minute line adds paint and build totals.
  1.4.0 Each server call now says who made it: "from
        2-simpleui-sidepanel.lua:830" when a patch called BookOrbit
        directly, "from BookOrbit" when it was BookOrbit's own tap or
        timer. The SimpleUI diagnostic (2.13.0+) also reads these, so a
        slow swipe line lists the server calls made while it ran.
  1.3.1 Wording only: header and log text rewritten direct and plain;
        no functionality, behavior, or menu changes.
  1.3.0 Shared perf core (the same block the SimpleUI and other
        diagnostics use): it times every BookOrbit and BookOrbit Tweaks
        timer, logs slow ones with their file, logs screen updates and
        flashes with who asked for them (so the tweaks' ghosting flash
        shows up as FLASH lines), logs timers left waiting when the
        device sleeps, and writes a once-a-minute line with Lua memory
        and covers built. The 10-second heartbeat timer is gone (no
        timers rule): while the catalog is open, a timer holding the
        screen 250 ms+ or a tap 1 s+ is logged instead. Freeze time is
        now the last line written. Suspend / Resume still log the full
        window stack.
  1.2.0 Window stack and early return: Suspend, Resume, heartbeat,
        openCatalogBrowser exit and onCloseWidget exit now log the
        full window stack by name (bottom to top), the topmost visible
        window, and where the BookOrbit catalog sits in the stack (or
        that it is absent). openCatalogBrowser now logs explicitly
        when it early-returns because a catalog already exists -- the
        "nothing happens" case: the call finishes in ~0 ms, shows
        nothing, and leaves whatever was on top (e.g. the SimpleUI
        home screen after wake) on top. Paint-time board-cover logging
        is NOT in this version (that was a separate, not-yet-approved
        offer); creation-time board-cover logging from v1.1.0 stays.
  1.1.0 Sleep/wake and covers: Suspend and Resume are now logged (via
        UIManager broadcast/sendEvent, plus BookOrbit's own _onSuspend /
        _onResume when it handles them), and the heartbeat pauses while
        asleep, so a sleep gap no longer looks like a freeze. The
        catalog-open flag is fixed: it is set on a successful
        openCatalogBrowser, not read off the plugin instance (v1.0.0's
        "catalog browser=absent" was wrong). Cover building is logged:
        buildCoverWidget (path, state, KOReader night mode, the tweaks
        toggle state, and the finished image's original_in_nightmode
        flag) for the first 8 covers and every 50th after, plus the
        first 3 dashboard board cover creations. The tweaks toggle state is also
        logged at plugin instantiation. v1.0.0's premise note: KOReader
        core's ImageWidget already defaults original_in_nightmode to
        true, so the tweaks toggle setting it to true is a no-op on
        current core -- the cover logging here is what shows where an
        inverted cover actually comes from.
```
