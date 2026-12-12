# Quick Shelf diagnostic changelog

`debug/2-zz-shortcutstoolbar-quick-shelf-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.4.3 (2026-12-12)

- The first-run line says when it started ("started Dec 12 12:51 PM"); it printed the raw clock number labelled "# started".

## 1.4.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.4.2 - Finds SimpleUI 3.2's renamed modules (and 3.1's).
  1.4.0 - Logging time and stop-after can be set in Add-ons › Debugging (for
          all diagnostics or this one), and End Logging Now stops this log
          until the next start (debug timing contract v1). Defaults unchanged.
  1.3.0 - Critter menu remarks: each time the tab-bar critter (On Library
          Toolbar) picks a menu remark, one line: the
          submenus it saw (deepest first), the tab, which lines it chose
          (key), the critter and phrase-bank version, and what it said.
          "saw no submenu" with a submenu open means it couldn't read the
          name. Opens the 15-minute window if it isn't open yet, so it
          works in the file browser. Needs Quick Shelf 1.5.0+.
  1.2.0 - Shared perf core (the same block as the other diagnostics):
          Quick Shelf timers that hold the screen 80 ms+, flashes it asks
          for, timers left waiting at sleep, and a once-a-minute perf line,
          inside the 15-minute window. The 24 hours now start per version
          (the state file keeps the version), so an update isn't already
          expired when it arrives.
  1.1.1 - One line per entry: messages and popups with line breaks are
          joined with " / " (they used to split into untagged lines), and
          the invisible text-direction marks around file paths are
          removed.
  1.1.0 - Renamed with the patch (Quick Shelf, was Recent Books): new file
          name, [shortcutstoolbar-quick-shelf] tag and state file. Delete
          2-zz-shortcutstoolbar-recent-books-diagnostics.lua.
  1.0.2 - Cover time no longer counted twice when SimpleUI's cover lookup
          itself reads CoverBrowser's cache (it showed more cover time
          than the whole strip took).
  1.0.1 - Logs the refresh type each page change asks for (flashui =
          ghost-free). Swipes that change nothing are no longer expected.
  1.0.0 - First version.
```
