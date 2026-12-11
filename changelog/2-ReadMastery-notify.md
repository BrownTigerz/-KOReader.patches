# ReadMastery Notify changelog

`2-ReadMastery-notify.lua`, newest first. Everything before 1.0.7 was moved here unchanged from the patch file on Dec 10, 2026.

## 1.0.7 (2026-12-10)

- Works with SimpleUI 3.2.0, which renamed its critter files: Critter Reacts (SimpleUI) finds the critter under the new names, and the old ones on older SimpleUI.
- Loop counters renamed from `_` to `_i` / `_j` (`_` is gettext's name; house rule). No change in behaviour.

## Before 1.0.7 (from the patch file)

```
  1.0.6 (2026-10-24) - SimpleUI Critter: new "Critter Reacts (SimpleUI)"
    toggle (default ON). Level ups, achievements (tier ups too), streak
    milestones and completed quests queue up for SimpleUI 3.0's Critter,
    which comments on the most important one the next time the home
    screen shows it (a finished book still comes first) and gets a
    little happier. In its chat the Critter
    can offer one of today's daily quests ("I'll do it" / "Not today" /
    "What's in it for me?") and later ask how it's going; finishing a
    quest you said you'd do gets its own line. Near the end of the week
    (last 2 days), month (last 5) or a seasonal quest's month (last 7),
    it nudges once a day toward a quest still in reach: a "finish N
    books" quest one book short with your closest-to-done book named
    ("4 days left for Bibliophile. The Hobbit is 91% done."), the
    seasonal book quest, or pages / minutes still to go - in its bubble
    and as a chat ("Let's finish it" / "Which book?" / "Not this
    time"). Uses SimpleUI's own
    critter files, nothing on a timer. ReadMastery's popups unchanged.
  1.0.5 (2026-10-22) - A tap on a Banner toast itself now only dismisses
    it. It also reached whatever was underneath: with the toast in the
    top-right corner, dismissing a quest toast fired the reader's
    top-right corner gesture (here, "set current page as reading
    location", which moved the saved location). Taps and swipes
    elsewhere still close the toast and go through as before.
  1.0.4 (2026-10-11) - Title case for all user-facing menu texts, per
    the shared convention: style options, banner position label,
    duration options ("2 Seconds"), and the font picker's default
    entry. Notification/toast strings untouched.
  1.0.3 (2026-10-11) - Shared notification contract v1: publishes
    _G.__readmastery_note(text, timeout) on successful install, so
    other patches can show a status note in the user's chosen style
    (Banner with configured position, timeout overriding duration;
    Compact/Full fall through to the CompactBox modal, same as
    dispatch()). Not gated on the Notifications toggle - fires
    whenever the patch is installed. Returns true when shown.
  1.0.2 (2026-10-09) - Restored the one-shot guard on the achievement
    detail popup's close hook, so a double onCloseWidget fire (tap plus
    a second close path) can't reopen the achievements list twice.
  1.0.1 (2026-10-02) - Full style now always delegates streak-milestone
    notifications to the real plugin, even for milestone days this file
    doesn't have hardcoded itself (previously these were silently
    dropped under Full style). Preview's Full-style path no longer
    passes a bare nil for self. The whole one-time setup is now
    wrapped so a failure anywhere in it shows a visible error and can
    retry, instead of failing silently and uncaught.
  1.0.0 (2026-10-02) - First release.
```
