# Shortcuts Toolbar Icon Tweaks changelog

`2-shortcutstoolbar-icon-tweaks.lua`, newest first. Everything before 1.17.3 was moved here unchanged from the patch file on Nov 27, 2026 (the file kept no dates).

## 1.17.3 (2026-11-27)

- With OrbitShelf 2.2.7 or newer and its Use BookOrbit switch off, holding a Calibre or Bookshelf shortcut does the shortcut's own hold (its edit dialog), as without the BookOrbit plugin.
- The changelog moved from the patch file to this file.

## Before 1.17.3 (from the patch file)

```
  1.17.2 Icon Tweaks: each icon's settings are in an Icons submenu, so Hold
         Actions and Reset are on the first page. Icon Tweaks sits before
         the plugin's Reset settings, which stays last in the Shortcuts
         toolbar menu. Same saved settings, nothing resets.
  1.17.1 Holding a Calibre or Bookshelf shortcut for BookOrbit closes the
         top menu first, so it's gone when you leave BookOrbit (it stayed
         open under BookOrbit).
  1.17.0 Hold a Bookshelf shortcut for BookOrbit directly, no menu: hold a
         custom shortcut that goes to the Bookshelf home screen to open
         BookOrbit. New per-hold Flip Tap And Hold: tap runs the hold
         action, hold runs the button's normal tap. Hold Actions menu
         restructured: each hold action is its own group with Enabled and
         Flip Tap And Hold. Without the BookOrbit plugin, or with a hold
         off, holding opens the shortcut's edit dialog as before.
  1.16.0 Hold a Calibre shortcut for BookOrbit directly, no menu: hold a
         custom shortcut that connects to (or disconnects from) Calibre to
         open BookOrbit. New Hold Actions toggle, on by default. Without
         the BookOrbit plugin, holding opens the shortcut's edit dialog
         as before.
  1.15.0 Hold Actions menu (Icon Tweaks → Hold Actions): each hold action
         can be turned off, giving the plugin's own hold back (built-ins
         flash their name, custom shortcuts open their edit dialog). New:
         hold a custom shortcut that toggles SSH to open Bluetooth from
         the Kobo plugin (OGKevin/kobo.koplugin): Turn Bluetooth On / Off,
         Scan For Devices, Paired Devices. Without the Kobo plugin the
         shortcut's edit dialog opens as before. A Wi-Fi / SSH change
         redraws the toolbar once, with every changed icon, instead of once
         per icon. Bluetooth notes: the Kobo
         plugin's Bluetooth messages ("Scanning for Bluetooth devices...",
         "Bluetooth enabled", "Failed to connect to ...") show in Network
         Tweaks' style (Banner / Minimal) like its Wi-Fi notes; with Normal,
         or without Network Tweaks, they stay as they are. No setting.
  1.14.3 Follow Bluetooth: falls back to the Kobo plugin's D-Bus helper
         when the plugin itself isn't found (still greyed out on device
         with 1.14.2). Tells diagnostics where Bluetooth was found.
  1.14.2 Fix: Follow Bluetooth was always greyed out. KOReader names the
         Kobo plugin after its folder, not its internal name, so it
         wasn't found; it's now found whatever the folder is called.
  1.14.1 Fix: tapping a Menu Action shortcut in the library's top menu left
         that menu stuck on screen until a restart (the toolbar plugin
         opened a second copy to run it). It now runs in the open menu and
         closes it, like the reader toolbar. New indicator: Follow
         Bluetooth (Kobo plugin), works with its Toggle / Enable / Disable
         Bluetooth system actions. Menu toggle option renamed "Follow Menu
         Toggle (Menu Action Shortcuts)" so it's clear why it's greyed out
         on other shortcuts.
  1.14.0 New indicator: Follow Menu Toggle. For a custom shortcut set to a
         menu action, the icon follows that menu item's ✓ (e.g. Bluetooth
         Enable/Disable from the Kobo plugin). Read once per toolbar open;
         after a tap from a bar that stays open (library bar, home screen)
         it re-checks until the ✓ changes. Greyed out for system-action
         and open-a-menu shortcuts.
  1.13.0 The reader and library top menus close when the device goes to
         sleep, so they're not still open on wake (or in a sleep screen
         that shows the current page).
  1.12.2 Title case for all user-facing menu/item labels ("Reset All Icon
         Tweaks", "Night Mode", "Power Off", ...). First letter of each
         word only; SimpleUI/X-Ray/Wi-Fi/SSH-style names untouched.
  1.12.1 Trimmed: the one-time 1.6 settings migration is gone (it has run;
         old per-view entries are still read as a fallback). Modules used
         on every redraw/event are looked up once at load instead of each
         time. Small duplicates removed. No behaviour change.
  1.12.0 Reader toolbar opens ~110 ms faster after the first time: the
         book cover thumbnail is kept for the open book instead of being
         extracted and shrunk on every menu open (measured: 120-130 ms
         builds, 90% of it the cover). Re-done when the book or its custom
         cover changes.
  1.11.3 No timer left pending over sleep: the Wi-Fi-off event sent while
         going to sleep is synced once on wake instead (diagnostics
         flagged one 0.3s check scheduled while asleep).
  1.11.2 Fewer redraws (from on-device diagnostics): network events that
         arrive together are repainted once. With Network Tweaks
         installed, SSH / Calibre icons rely on its announcements alone:
         no catch-up checks after a tap and no 1.5s follow-up repaint. An
         SSH toggle went from 3 redraws to 1.
  1.11.1 Audit fixes: nothing is built for a button whose layout isn't
         recognised; a network repaint no longer replaces a pending SSH /
         Calibre catch-up check while a popup covers the toolbar; two
         KOReader/plugin lookups guarded so an error can't break a tap.
  1.11.0 Holding the built-in Search button (reader) opens the same power
         options as Restart. Tap still searches.
  1.10.0 Hold actions: built-in Wi-Fi opens the network list (Network
         Tweaks 1.6.0's "Choose network" when installed, else KOReader's
         own), built-in Restart opens Restart / Exit KOReader / Reboot /
         Power off. Custom shortcuts still open their edit dialog on hold.
  1.9.2  Merged with the 1.8.x fixes. Icons only redraw while their toolbar
         is on screen (a closed reader menu costs nothing; the 1.9.1
         fallback redrew the current page instead). A toolbar covered by a
         popup or dialog (e.g. "SSH server started") redraws its changed
         icons once when it closes. Button screen: asked from KOReader,
         falling back to the screen it was first drawn on. Toggle night
         mode also keeps the toolbar open. "Keep toolbar open" option
         removed: always on.
  1.9.1  Fix: an indicator could miss its update when a note or banner
         (e.g. Network Tweaks' "SSH on") was on screen: the repaint went to
         the note instead of the toolbar, and catch-up timers stopped
         early. Repaints now target the window that holds the button.
  1.9.0  SSH and Calibre indicators update the moment they change when
         Network Tweaks 1.4.0+ is installed (it announces the change).
         Calibre wireless connect / disconnect shortcuts keep the toolbar
         open too.
  1.8.0  Custom shortcuts set to Toggle SSH server / Toggle Wi-Fi / Turn
         Wi-Fi on / Turn Wi-Fi off no longer close the toolbar.
  1.7.0  Toolbar Wi-Fi icon and Wi-Fi/SSH/Calibre indicators follow network
         events instead of guessing on tap: correct after a background
         connect, a failed or cancelled connect, auto-disconnect and sleep.
         Wi-Fi shows as on while a connection is in progress. Wi-Fi no
         longer uses the tap catch-up timers.
  1.6.0  Custom shortcuts merged: one menu entry each, tweaks apply in
         reader, library and home. Grouped by action, not name. Existing
         per-view settings move over automatically (library copy wins if
         they differed).
  1.5.4  Fix crash on tapping a tweaked icon: the swapped/main image could
         have no size info (when the off icon was drawn, or tapped before
         first paint), and IconButton's tap highlight needs it.
  1.5.3  Tap-toggle name lookup cached per toolbar build (was per redraw);
         failed state reads no longer count as "on"; header updated.
  1.5.2  Catch-up timers: one per button, cancelled on re-tap, stop as soon
         as state changes; only for Wi-Fi/SSH/Calibre.
  1.5.1  Old off-state icon freed on rebuild; comment on invert handling.
  1.5.0  Calibre connection indicator.
  1.4.0  SSH server indicator; tap toggle synced across reader/library;
         custom shortcuts labelled by view in the menu.
  1.3.0  Tap toggle indicator for custom shortcuts. Fix: built-in icons
         weren't matched, so only custom icons got tweaks.
  1.2.1  Safer button matching (icon + size + spacing, stops on mismatch);
         image slot found instead of assumed.
  1.2.0  On/off styles: inverted when off / inverted when on.
  1.1.0  On/off indicator (Wi-Fi, frontlight, night mode): dim or alternate
         off icon. Fix: Keep original / Inverted no longer draw a white tile.
  1.0.0  Custom icons per shortcut, global and per-icon colour modes.
```
