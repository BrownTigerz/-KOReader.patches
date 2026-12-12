# Shortcuts Toolbar diagnostic changelog

`debug/2-zz-shortcutstoolbar-diagnostics.lua`, newest first. Everything before was moved here unchanged from the file on Dec 12, 2026.

## 1.2.1 (2026-12-06)

- Real memory (Lua, KOReader, device free) in its regular lines and at sleep / wake, and its own load cost at start (the full-day memory test).

## Earlier (from the file)

```
  1.2.0  - Logging time and stop-after can be set in Add-ons › Debugging (for
           all diagnostics or this one), and End Logging Now stops this log
           until the next start (debug timing contract v1). Defaults
           unchanged.
  1.1.0  - Shared perf core (the same block as the other diagnostics):
           Shortcuts Toolbar and Icon Tweaks timers that hold the screen
           80 ms+, flashes they ask for, timers left waiting at sleep, and
           a once-a-minute perf line, inside the 5-minute window. The
           24 hours now start per version (the state file keeps the
           version), so an update isn't already expired when it arrives.
  1.0.11 - One line per entry: messages and popups with line breaks are
           joined with " / " (they used to split into untagged lines), and
           the invisible text-direction marks around file paths are
           removed.
  1.0.10 - Bluetooth lookup check: logs where icon tweaks found the Kobo
           plugin's Bluetooth (or that it didn't), plus what's actually
           there: plugin entries named like "kobo", whether they carry the
           Bluetooth part, and the plugin's loaded Bluetooth modules.
  1.0.9 - Fix: a menu toggle reading "off" was logged as "unknown".
          Also times icon tweaks 1.14.1's Follow Bluetooth reads, and logs
          when a library Menu Action shortcut opens a second copy of the
          menu (the stuck-menu bug 1.14.1 fixes).
  1.0.8 - Times icon tweaks 1.14.0's Follow Menu Toggle: each read of a
          menu item's ✓ (e.g. Kobo plugin Bluetooth, which runs a D-Bus
          query), its result, and how many reads per toolbar build.
  1.0.7 - Watches icon tweaks 1.13.0's close-on-sleep: which top menus
          were open when the sleep screen was set up, how long closing
          them took, and flags any still open at sleep or on wake.
  1.0.6 - Shared-log rotation cap raised from 256 KB to 2 MB
          (SHARED_MAX_BYTES = 2 * 1024 * 1024, identical across all
          diagnostics per the shared-log contract).
  1.0.5 - Shared log contract v1: lines now go to the shared
          koreader/diagnostics.log with a [shortcutstoolbar] tag and
          2 MB rotation (older part kept as diagnostics.log.old).
          The +Nms timing column stays on the line content. The expiry
          stamp moved to shortcutstoolbar-diagnostics.state.
  1.0.4 - Shared notification contract v1: the "done" note now routes
          through shared_note() (Network Tweaks banner style, then
          ReadMastery notify style, then the stock Notification widget),
          never over the sleep screen.
  1.0.3 - Restored the SSH/Calibre event names dropped in 1.0.2: they ARE
          real KOReader broadcast handlers (SSH.koplugin implements
          onToggleSSHServer; calibre.koplugin implements
          onStartWirelessConnection / onCloseWirelessConnection), and the
          icon patch itself broadcasts them for toggle shortcuts. The
          1.0.2 removal was based on a frontend/-only grep that missed
          plugins/ -- corrected.
  1.0.2 - No timers of its own: the 5-minute window now closes on elapsed
          time checked at every hooked call (per the "No timers" spec).
          Dated log timestamps. Night-mode reading falls back the same
          way the icon patch does. Expiry stamp rides in the start banner.
          "Expired" line written once per start after expiry. Dropped the
          dead SSH/Calibre event names (not real KOReader events).
  1.0.1 - First version.
```
