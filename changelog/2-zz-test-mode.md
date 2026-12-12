# Test Mode changelog

## 1.0.5 (2026-12-12)

- One switch (TK, m80): with the Debugging Menu 1.6.1, turning Test Mode on when its patch isn't loaded asks once, moves the patch in and restarts, and Test Mode turns itself on as KOReader comes back: the same copy and checks as turning it on by hand (a failed copy leaves it off and says why). Turning it off is unchanged: the Put Back picker, then the patch goes back to patches/debug/.

## 1.0.4 (2026-12-05)

- Safety (TK's Kobo test lost data with 1.0.3). On a Kobo KOReader's folder is the relative path ".", and 1.0.3 built the copy folder from "/" (the read-only system), so nothing was copied, every file was taken for new, and Put Back removed History, OrbitShelf's book data and state, and two books' settings.
- Now: real paths; every copy is read back and checked; if any copy fails, Test Mode doesn't turn on (and says why).
- Put Back only runs from a complete, checked copy, never removes a file it didn't see missing, and never wipes a book it has no copy of.
- Before Put Back changes anything, what's there now is copied to `test-mode/safety/` (the last 3 kept).
- Books downloaded during the test are only removed when the list of books from before is complete.
- The turn-on screen says "copied first"; the coloured dot before each heading lines up with it (it sat under the first letter).
- Changelog moved here from the patch file.

## 1.0.3 (2026-12-03)

- Put Back: turning it off now puts back History, look-ups and saved words, OrbitShelf's book data, queue and state, and (if you tick it) settings, and removes books downloaded during the test, from a picker with a tick per kind of thing and a list behind each count. Keep Everything asks first.
- Turned off with a book open: asks once you're back in the file browser. The 24-hour turn-off puts back what's ticked by itself. Copies kept until the next test.
- The Debugging Menu (1.5.1+) switches the patch off only once Put Back or Keep Everything is picked.

## 1.0.2 (2026-11-10)

- With the Debugging Menu patch (1.4.4+) the Test Mode menu moves to the top of Add-ons → Debugging and leaves Add-ons → Maintenance and Tools. Without it, nothing changes.

## 1.0.1 (2026-11-10)

- Statistics' and BookOrbit's (and Progress sync's) handlers weren't held back: KOReader wraps a plugin's event handlers in a callable table, which 1.0.0 took for "not there" (crash.log: "couldn't find ..."). They're held back now.

## 1.0.0 (2026-11-10)

- First version.
