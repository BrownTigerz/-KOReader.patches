# Patch Backup & Restore changelog

`2-backup-patches.lua`, newest first. Everything before 3.3.0 was moved here unchanged from the patch file on Dec 11, 2026.

## 3.3.0 (2026-12-11)

- A patch or plugin can now hand over a whole folder of its own inside koreader/settings/ (`folders = { { dir = "x", skip = { patterns } } }`): every file under it, sub-folders included, goes into its backup with its path, minus what the skip patterns leave out (caches, things that can be rebuilt). Restoring puts each file back in its folder, making the folders first. At most 2,000 files per target. First use: OrbitShelf (2.2.18), whose settings, history and recorders live in settings/orbitshelf/.
- The in-file changelog moved to this file.

## Before 3.3.0 (from the patch file)

```
  3.2.1  2026-11-11
    - Update check said "Not Installed" for a main patch switched off
      in patches/debug/ (Test Mode, via the Debugging Menu's switch):
      main patches were only looked up in patches/. They now get the
      same two-folder lookup as diagnostics — the active copy wins,
      a switched-off copy still shows its version.
  3.2.0  2026-10-31
    - One Backups list: every backup (Everything, each patch or plugin,
      safety backups) and every patch file an update replaced, newest
      first. Tap one to restore, put back or delete it; hold it for
      what's in it. Delete All Backups sits at its top. Replaces the
      Everything, Undo A Patch Update and One Patch Or Plugin menus.
    - Back Up Now: Everything or one patch or plugin; hold a row for what
      a backup made now would hold.
    - Include In Everything: Patch Files, Settings, Icons, SimpleUI Quotes
      (all on). Safety backups always take everything.
    - New targets: Reading Log (its own settings file: pages, cards, tabs,
      theme, goals; Reading Log Tweaks' keys stay with that patch) and
      BookOrbit (the plugin's settings, without its sign-in or caches; a
      restore keeps this device's sign-in). Targets can now name exact
      keys, skip key prefixes, and keep fields out of a setting.
    - With the Add-ons patch 1.2.0, Device Backup & Restore and this sit
      together in one Backup & Restore menu.
  3.1.3  2026-10-31
    - Patch Backup & Restore's menu: toggles first (Auto-Backup After
      Updates, Logins In Device Backups), then Keep Last, then the backups
      (Everything, Undo A Patch Update, One Patch Or Plugin), then Copy
      Latest Everything, Icons, Delete All Backups and Check for Patch
      Updates.
  3.1.2  2026-10-30
    - Fix: restoring one patch or plugin crashed (the readable-safety-backup
      check was used before it was declared, so it was nil there).
    - Keep Last N only deletes old Everything backups while Auto-Backup
      After Updates is on; before, every manual Everything backup past the
      fifth was deleted without asking.
    - Unused settings keys removed; changelog no longer promises a cloud
      copy (Copy Latest Everything copies to a folder).
  3.1.1  2026-10-30
    - True selective restore: patch files / settings / icons can be restored
      independently (unpackTarget respects settings vs icons flags).
    - Auto Everything also runs after a successful Tidy (same opt-in toggle).
    - History offers Restore Only Settings and Restore Only Icons separately.
  3.1.0  2026-10-30
    - Auto Everything backup after a successful patch update (opt-in).
      Keeps only the last N Everything backups (default 5, configurable).
    - Selective Restore Everything: choose patch files, settings, and/or icons.
    - History: contents summary (targets + file count) for Everything zips.
    - Icons: Tidy All targets that have icons in one action.
    - Copy latest Everything to a folder you pick (a USB or sync folder).
    - Safety: restore/tidy verify the safety backup is readable before
      changing anything; clearer progress notes on large Everything ops.
    - Patch authors: BK.registerFromPatch() convenience helper.
  3.0.0  2026-10-30
    - Everything: one zip with every patch file (patches/ and patches/debug/),
      critter-phrases.lua, SimpleUI's sui_quotes/ folder and every target's
      settings, settings files and icons. Restore Everything puts it all
      back after an "everything before restore" backup; on a new device,
      patches that came back with it get their settings on the next start.
    - Undo a patch update: the updater keeps the copy it replaces (last 3
      per file); put any of them back, the current one is kept too.
    - Patches register themselves: targets can have several prefixes
      (setting_prefixes) and keys left out (skip_keys). New targets:
      Reading Log Tweaks, BookOrbit Tweaks (server logins left out),
      Network Tweaks and SimpleUI Side Panel (they register themselves;
      the side panel is also built in, for its older versions). Built-in targets give way to a patch that
      registers the same id.
    - Menu: Everything, Undo A Patch Update and One Patch Or Plugin (the
      per-target entries) up top; Icons stays its own submenu.
  2.4.10 2026-10-30
    - Wording only: with the Add-ons menu it's under Add-ons → System.
  2.4.9  2026-10-30
    - Patch updates also cover Quotes.lua: it's found in (and installed
      to) settings/simpleui/sui_quotes/, where SimpleUI reads it, instead
      of patches/. Files that aren't patches (critter-phrases.lua,
      Quotes.lua) get their own Extras heading in the list.
  2.4.8  2026-10-27
    - Wording only: error notes use contractions like the rest of the
      file ("Couldn't create the zip" instead of "Could not create
      zip"), and the zip-support notes say what they mean ("can't
      make/open zips"). Nothing works differently.
  2.4.7  2026-10-23
    - Update check right after it turned Wi-Fi on: "Couldn't Fetch the
      Version List. host or service not provided". Wi-Fi reports
      connected a moment before the address lookup (DNS) is ready, and
      the fetch went out in that gap. When this check just connected,
      a failed fetch is tried again up to twice, 2 s apart.
  2.4.6  2026-10-23
    - Update check with Wi-Fi off showed "Couldn't Connect to Wi-Fi." a
      second after you'd connected from the network list. It was waiting
      on a connectivity check that the network list's own connect clears
      (KOReader cancels every pending one at once), so it never heard
      the connection and ran out its 60 s. It now checks the connection
      itself once a second while it waits (only during a check, nothing
      otherwise), and goes ahead the moment Wi-Fi is up, however it
      connected.
    - It also stops waiting when the connect gives up (Wi-Fi back off,
      nothing connecting), instead of a full minute; with Network Tweaks
      that one already shows "no known network · tap to choose one", so
      there's no second popup. Without it, the failure is a short note,
      not a popup you have to close.
    - Tapping Check for Patch Updates again while one is still waiting
      for Wi-Fi is ignored (each tap started its own wait and its own
      "Couldn't Connect" a minute later: two at once at 11:55 AM).
  2.4.5  2026-10-23
    - Update check with Wi-Fi off: the 60 s connect timeout was left
      waiting after Wi-Fi connected (and through sleep, if the device
      slept within that minute). It's cancelled the moment the check
      gets its answer.
  2.4.4  2026-10-23
    - Update status read "2.12.0: 2.12.1 → 2.12.1" (new version twice,
      old one where the label goes). Now "Update Available (2.12.0 →
      2.12.1)", same style as "Up to Date (x)".
    - Update check reads only the first 16 KB of each installed patch
      for its version (every version line sits well inside it), the
      whole file only when nothing's found there. Was reading ~1.5 MB
      across 23 files on every check.
    - Counts read right when there's one: "1 backup deleted", "Delete
      the 1 patch backup", "1 icon", and so on.
  2.4.3  2026-10-23
    - Tweaks Menu hide logic: registry probe only, file-existence
      fallback removed — the file alone can't prove v1.0.6+, and hiding
      for older versions would lose the updater entry entirely.
  2.4.2  2026-10-23
    - Tweaks Menu detection now probes package.loaded.tweaks_mods
      (active flag + v1.0.6+ version gate) per the Tweaks Menu spec;
      file-existence remains as fallback.
  2.4.1  2026-10-23
    - Tweaks Menu integration: updater exposed as
      _G.__backup_patches_check_updates() for Tweaks Menu to call; when
      Tweaks Menu is installed, Backup's own "Check for Patch Updates"
      entry hides (updater runs from Tweaks Menu instead).
  2.4.0  2026-10-19
    - REMOVED: .koplugin.zip plugin update support (unreliable; use
      Storefront for plugins instead). Updater is Lua-patches-only again.
      Removed isPlugin/pluginDirName/pluginVersion/rmTree/writeTempFile,
      table-format manifest entries, and the Plugins section header.
  2.3.8  2026-10-19
    - CRITICAL FIX: plugin install used "_" as a throwaway var, shadowing
      gettext and crashing after the wipe — leaving no plugin installed.
      Plugin updates now unzip to a temp dir, validate, then swap: the
      old install is never touched until the new one is proven good.
  2.3.7  2026-10-19
    - Plugin updates now wipe the old plugin directory before unzipping
      fresh, so files removed in the new version don't linger as stale.
  2.3.6  2026-10-19
    - Updater: log HTTP code and byte count immediately after each
      download, before any file handling, to diagnose silent failures.
  2.3.5  2026-10-19
    - Updater: per-target pcall so a Lua error during one download can
      never silently kill the whole update (Trapper only logs). Errors
      now appear in the failure list.
  2.3.4  2026-10-19
    - Hotfix: table-format manifest entries crashed the status menu —
      the update-available text passed the raw table to T(), whose
      string.gsub can't format tables. Now uses the extracted string.
  2.3.3  2026-10-19
    - Fixed "Installed Is Newer" false positive for table-format manifest
      entries: version comparison now uses the extracted version string,
      not the raw table. Downloader follows HTTP redirects (GitHub
      release assets). Unzip failures now report the actual error and
      reject non-zip downloads.
  2.3.2  2026-10-19
    - Updater status list: plugin (.koplugin.zip) entries now appear
      under their own "Plugins" header, separate from Patches and
      Diagnostics. Added version-comparison tracing for plugins.
  2.3.1  2026-10-19
    - Manifest entries can now be { version = "x.y.z", url = "https://" }
      tables for cross-repo downloads (e.g. a plugin release asset);
      the updater uses the given URL directly.
  2.3.0  2026-10-19
    - Updater now handles .koplugin.zip manifest entries: downloads the
      zip, unzips into plugins/<name>.koplugin/, and reads the version
      from the plugin's _meta.lua instead of the Lua-text regex. Remove
      works on plugin directories too.
  2.2.12  2026-10-18
    - Updater Wi-Fi connect: the "Connecting to Wi-Fi…" status now goes
      through the shared notification contract (styledNote) instead of
      bypassing it.
  2.2.11  2026-10-18
    - Updater install: verify the write (f:write/f:close results and
      on-disk size vs download size) before renaming over the old patch,
      so a short write on a nearly full disk can't silently replace a
      working patch with a truncated file.
  2.2.10  2026-10-16
    - Login stripping now also covers backup.koplugin's new cloud
      credential files (settings/backup_cloud_creds.lua and
      settings/backup_cloud_tokens.lua), so WebDAV/FTP/SFTP passwords
      and OAuth tokens don't leak into backups.
  2.2.9  2026-10-16
    - Tapping a status row now pops up its actions: Update / Reinstall /
      Install depending on state, plus Remove for any installed patch
      (except this patch itself). Remove asks for confirmation and
      offers to also remove the paired diagnostics file.
  2.2.8  2026-10-14
    - Fixed the status menu never appearing: the v2.2.5 section-header
      loop used "for _, e", shadowing gettext's "_" with the loop index,
      so _("Diagnostics") tried to call a number. Renamed to "for i, e".
  2.2.7  2026-10-14
    - Menu build/show wrapped in pcall with trace on failure, to
      capture the exact error when the status list doesn't appear.
  2.2.6  2026-10-14
    - Added updater trace points around the status menu build/show
      to diagnose the menu not appearing when all patches are
      already up to date.
  2.2.5  2026-10-13
    - Updater list groups entries under labeled "Patches" and
      "Diagnostics" headers, easier to scan and tap the right one.
  2.2.4  2026-10-13
    - Updater UX per on-device feedback: no more progress bar (e-ink
      flicker) — a plain "Downloading <name>..." text shows per file
      instead. Wi-Fi is left on after updating, no longer turned back
      off.
  2.2.3  2026-10-13
    - Updater rows are tappable: tap an outdated row to update just that
      patch, tap an up-to-date row to reinstall it, tap a not-installed
      row to install it. The status list always shows (even when
      everything is up to date), and "Update All Patches (N)" is always
      listed — with nothing outdated it just says so.
  2.2.2  2026-10-12
    - Updater trace hooks for the diagnostics patch: manifest fetch,
      per-patch compare decisions, Wi-Fi on/off, downloads and the
      restart prompt are reported via _G.__backup_updater_trace
      (no-op when no diagnostics is watching).
  2.2.1  2026-10-12
    - Updater refinements: per-patch status list (Up to Date / Update
      Available / Installed Is Newer / Not Installed / Unknown Version)
      in a scrollable menu; diagnostics included (active copy in
      patches/ wins, stale duplicate in patches/debug/ cleaned up);
      Wi-Fi turns on automatically when off and is turned back off
      after (announced); per-file progress bar; success/failure summary
      before the restart prompt. Downloads remain strictly forward-only.
  2.2.0  2026-10-12
    - On-device patch updater: "Check for Patch Updates" fetches
      patch-versions.lua from the GitHub repo over Wi-Fi, lists outdated
      patches, downloads them into koreader/patches/ and prompts to
      restart. Failures are plain popups, never silent.
  2.1.3  2026-10-11
    - Menu item texts use title case (e.g. "Delete All Backups"), matching
      the Debugging Menu convention. Notification strings, dialog bodies
      and help text are untouched.
  2.1.2  2026-10-11
    - Result notes use the shared notification contract v1: Network Tweaks'
      note first, then ReadMastery's, then the KOReader popup.
  2.1.1  2026-10-09
    - Device backups: a settings file holding logins that can't be read is
      left out instead of going in whole; entry names starting "./" are
      handled. The icon and logins handling only applies to the backup
      being made, never to another file the plugin writes meanwhile.
    - Per-target backups list only the icons that made it into the zip;
      restore ignores icon names in a backup that aren't plain file names.
    - Menu hook skips a menu it can't hook instead of failing.
    - Tested with backup.koplugin 26.10.8 (stable, with icons).
  2.1.0  2026-10-03
    - Results (backed up, deleted) follow Network Tweaks' notification
      style: Banner, Minimal corner note, or Normal popup. Questions,
      restart prompts and failures stay popups. Without Network Tweaks,
      nothing changes.
  2.0.0  2026-10-03
    - Menu renamed Patch Backup & Restore
    - Device Backup & Restore integration: icons carried along with
      their paths fixed on restore, logins left out by default
    - Icons: Tidy icons and Unused icons
    - SimpleUI support (its own settings file and sui_icons/ folder)
    - Delete all backups, per target and for everything
    - Relative icon paths (Kobo) handled; KOReader's built-in icons
      never touched
    - Restore and Tidy stop if their safety backup can't be made
  1.0.0  Per-target backups with icons, restore, history.
```
