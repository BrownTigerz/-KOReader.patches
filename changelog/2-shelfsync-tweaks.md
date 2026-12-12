# ShelfSync Tweaks changelog

`2-shelfsync-tweaks.lua`, newest first. Everything before 1.16.0 was moved here unchanged from the patch file on Dec 10, 2026. (The 1.15.0–1.15.4 test line of Nov 16–20 was dropped and never released; 1.16.0 is built on the released 1.14.3.)

## 1.16.2 (2026-12-11)

- Quiet Sleep And Wake (TK: no risky Wi-Fi at sleep): while the sleep screen is up, ShelfSync may no longer turn Wi-Fi on. Its "Enable wifi on demand" did, inside KOReader's sleep window (the Kobo once had to kill Wi-Fi to sleep, Dec 11). Wi-Fi already on: sent at sleep as before (the Kobo waits up to 5 s, now timed by the clock). Wi-Fi off: the progress stays queued and goes out on the first page turn after waking, once the Kobo is fully awake (ShelfSync may turn Wi-Fi on then, as usual), not the moment Wi-Fi comes back on wake. Closing the book still sends right away. Help text says this.
- Final polish: the diagnostic's trace reads "page 20 is less than 5 pages past the last sync (page 16)" (was "20 pages is under 5 pages past…").

## 1.16.1 (2026-12-10)

- Quiet Sleep And Wake (TK): at sleep, under 5 pages since the last sync (or what the site already has) sends nothing; the pages add up and go with a later sleep. Counted the same way when ShelfSync syncs by percentage (5 pages of that book). Closing a book still sends whatever changed. A sleep with nothing to send turns Wi-Fi off at once.

## 1.16.0 (2026-12-10)

- New, off by default: **Quiet Sleep And Wake**, in ShelfSync's own menu (Settings › Progress tracking settings), right under "Sync only when a reading session ends", and greyed out unless that's on. KOReader turns Wi-Fi off before it tells plugins the device is going to sleep, so ShelfSync's sleep update never had Wi-Fi: it was queued and sent after the next wake, with the look-ups that come with it. With this on, sleep keeps Wi-Fi up (the sleep screen already showing) until ShelfSync's send is done, or 5 seconds at most, then turns it off. It never turns Wi-Fi on; a send that doesn't finish stays queued, as before.
- Fix: ShelfSync's wake look-up (2 s after waking) or a read-cache retry still waiting no longer runs through sleep. When the Kobo went back to sleep within 2 s of waking it could turn Wi-Fi back on during sleep ("Kobo suspend: had to kill Wi-Fi", Dec 7). ShelfSync starts it again on the next wake.
- The in-file changelog moved to this file.

## Before 1.16.0 (from the patch file)

```
  1.14.3   Polish for release: "link restored" and "status question
           skipped" go to the ShelfSync diagnostic only (while it's
           logging), not crash.log.
  1.14.2   Settings menu: the tweaks' settings are in one Settings ›
           Tweaks submenu instead of mixed in with ShelfSync's own, in
           three groups: Auto Re-login; Retry Autolink, Remember Links,
           One "Linked To" Note, Remember Ignore; Hide Providers. Same
           saved settings, nothing resets.
  1.14.1   Remember Links also keeps books that were already linked
           (before 1.14.0, or another way) the next time they open, so
           they don't need linking again first.
  1.14.0   A quieter book open (each on by default, Settings toggles):
           Remember Links: links are also kept by the book file's
           fingerprint, so a book removed and downloaded again gets them
           back at once (no search, no "Linked to" notes); unlinking by
           hand forgets it. Remember Ignore: Ignore on "marked Read on ...
           Mark it as Currently Reading?" sticks for that book and site
           while its status there stays the same. One "Linked To" Note:
           a book open that links several sites shows one note naming
           them all. Kept in shelfsync_tweaks_memory.lua (up to 500
           books). The note's 2 s wait is dropped on sleep.
  1.13.1   Two cards in Bookshelf's book menu (hold a book) and the file
           browser's long-press menu: "ShelfSync: Link This Book" links
           just that book to the site you pick (Goodreads, Hardcover,
           StoryGraph; a site it's already linked to shows its link),
           shown to confirm first, nothing changed on the site; and
           "ShelfSync: Link All Books" opens the Link All Books list.
           Clean-up: two unused locals removed.
  1.13.0   Link All Books (Link & Update › Link All Books, file browser
           only): links every unlinked book to Goodreads, Hardcover or
           StoryGraph in one pass, for people without Bookshelf's
           Hardcover auto-link too. It uses ShelfSync's own matching
           (embedded id, ISBN, then title + author, as set in ShelfSync's
           Auto-link settings) but not its link step, so nothing changes
           on the site (no Currently Reading, no edition change); the
           link is written to the book's settings only. Slow on purpose
           (one book every 10 s Goodreads, 12 s StoryGraph, 3 s
           Hardcover), stops after 3 errors in a row, on sleep, when a
           book opens, or with a tap. The matches are shown first: tap
           one to skip it, then Save. StoryGraph skips audio-only
           editions and uses the edition you already have. Checked
           against ShelfSync 1.8.3.
  1.12.1   A Goodreads / StoryGraph request that stopped with an error
           (instead of returning) left "a tap can't cancel this" set, so
           the next unrelated background task anywhere in KOReader
           couldn't be cancelled by a tap either. It's cleared however
           the request ends now.
  1.12.0   Progress updates that keep failing on and off: ShelfSync runs
           each Goodreads / StoryGraph request in a background task that
           any tap on the screen cancels, so turning pages while a book
           opened killed the security-token fetch ("Could not extract
           CSRF token for progress update", then StoryGraph's sign-in
           redirect). Those requests now run without being cancelled by
           taps (still in the background, still with ShelfSync's own
           10-15 s network timeouts); a request ShelfSync shows its own
           message for is unchanged. If a progress update still fails
           for want of a token it's retried once at once with a fresh
           one, and only if that fails too a popup says so. The routine
           Goodreads lines (search fallback, token retry) moved from
           crash.log to the ShelfSync diagnostic (1.2.0+); a leftover
           comment above the Amazon sign-in code is gone, and the last 9
           `_` loop variables are renamed `_i` / `_k` (same sweep as the other patches).
  1.11.20  Clean-up: the vendored Goodreads storage module (never
           required by anything), unused
           requires and two empty checks left from the tracer are gone.
  1.11.19  Sleep ends a sync that's still running: its 2-minute Wi-Fi
           safety net and 60 s BookOrbit-step timeout are stopped and
           the sync is wrapped up there and then (sleep turns Wi-Fi off
           anyway, and the sync was already dropped on wake). Before,
           both timers waited through sleep, and after waking the safety
           net could switch off the Wi-Fi that reconnected on wake.
           Leftover comments from the 1.11.18 trim removed.
  1.11.18  Trim: 20 unused vendored login-module methods and the inert
           Goodreads login tracer (its enable switch was never wired,
           so it never logged anything) are gone. No behavior change:
           login, Sync All and the BookOrbit chain untouched.
  1.11.17  Sync All chain fix: look up the running BookOrbit instance
           (ReaderUI's "bookorbit" module), not the plugin class table
           from the loader — the class has no settings or open book, so
           1.11.16 always skipped BookOrbit as "not logged in".
  1.11.16  Sync All now chains BookOrbit when it is installed: after
           ShelfSync syncs the current book, BookOrbit syncs that same
           book, then Wi-Fi goes off. BookOrbit absent = ShelfSync-only,
           unchanged. The BookOrbit step pre-checks login, book open and
           book capture first, and has a 60 s timeout, so a BookOrbit
           sync that can't start or never reports back can't hold
           Wi-Fi on.
  1.11.15  Two more of this patch's timers no longer sit through sleep.
           (1) The autolink retry 5 s after Wi-Fi connects (one per
           provider): cancelled on sleep (it checked for sleep when it
           fired anyway; the next connect schedules it again). (2) A sync
           still waiting for Wi-Fi to settle when the device sleeps: its
           wait is stopped and the sync abandoned there and then, Wi-Fi
           lease released, instead of after waking (where it stopped
           anyway). The device turns Wi-Fi off for sleep itself, so it
           isn't switched off a second time.
  1.11.14  Nothing of ShelfSync's left waiting through sleep that sleep
           was meant to stop. (1) ShelfSync's retry scheduler: on sleep it
           "clears" its retries, but never recorded them, so a book-info
           retry (scheduler.lua) stayed queued and ran after waking with
           Wi-Fi off. Retries are now recorded and really cancelled when
           it clears. (2) This patch's own "Retrying ·" pass (5 s after a
           failed sync): put to sleep in that gap, the timer sat in the
           queue through sleep. It's cancelled on sleep now, and the
           update's Wi-Fi is released on wake, as before. Found by the
           ShelfSync diagnostics' sleep check.
  1.11.13  Updates and syncs no longer leave their 2-minute Wi-Fi safety
           timer waiting after they finish normally (it did nothing when
           it fired, but sat in the queue, through sleep). Found by the
           ShelfSync diagnostics' perf core. No change to Wi-Fi handling.
  1.11.12  Upstream ShelfSync LibraryThing provider: update-all skips
           tracks_progress == false engines (no more spurious "Failed"
           warning + wasted retry for LibraryThing-linked books);
           Hide Providers gains a LibraryThing toggle.
  1.11.11  Title case for all menu/item/button texts (menu entries,
           submenu titles, toggle rows, dialog titles and button labels).
           Notification/toast strings and upstream wording matchers
           unchanged.
  1.11.10  Shared notification contract v1: styledNote falls back to
           ReadMastery's _G.__readmastery_note when Network Tweaks is
           absent (or its shared note doesn't handle it).
  1.11.9   Header only: bundled login code is a goodreadskosync 1.15.0
           snapshot (was mislabeled 2.0.0). No behavior change.
```
