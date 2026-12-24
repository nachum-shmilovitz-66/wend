# Changelog

All notable changes to Wend. Newest first.

## [1.3.0] — 2026-12-24

- **Wend now checks for a new version by itself,** at start and once a day, and shows a notice that opens the release page. Turn it off with *Check for Updates Automatically*.

**Windows:** no new build in this release; the download remains 1.2.9.

## [1.2.10] — 2026-12-24

- **Fixed: text typed in the wrong layout both ways is now fixed in one go.** `zt, adhtv ברקקמ` becomes `זאת שגיאה Screen`.
- **Capitals the Hebrew layout can't type are put back** when only one letter fits: `ברקקמ` becomes `Screen`, not `creen`.

**Windows:** no new build in this release; the download remains 1.2.9.

## [1.2.9] — 2026-09-28

- **Check for Updates…** in the menu, under About Wend. It checks only when you choose it.

**Windows:** unchanged; the download remains 1.2.4.

## [1.2.8] — 2026-09-27

- **Fixed: Wend could freeze for 2 minutes.** Before a fix, Wend saves your clipboard so it can put it back afterwards. Some apps supply clipboard contents only when something asks for them. If that app didn't answer, Wend waited the system's full 2 minutes: double-tapping Shift did nothing, the menu wouldn't open, and the fix finally ran after your selection was gone. Wend now waits at most a second and then fixes the text anyway. Your clipboard is put back as before. The one exception is content its app never supplied, which couldn't be pasted anyway.
- **The diagnostic log records how long saving the clipboard took,** and when it timed out. As always, no clipboard content.

**Windows:** not changed in this release. The Windows build has the same weakness and needs its own fix. The Windows download remains 1.2.4.

## [1.2.7] — 2026-09-27

- **Fixed: a word that's real in both languages took two double-taps.** Some short words typed in the wrong layout are real words there too, and their conversion is also a real word. Wend saw the text as already correct and did nothing, so only the second ⇧⇧ within 2 seconds converted it. Double-tapping Shift is already telling Wend the text is wrong, so it now converts on the first press. Double-tap again to convert it back. Text that reads correctly and has no equally good conversion is still left alone.
- **Fixed: a fix could paste your selection back unchanged.** When the active keyboard layout wasn't the one the text was typed in, as after switching layouts, Wend could pick a "conversion" that changed nothing and paste it back. The fix looked dead, and pressing again did the same thing. Wend now only picks a conversion that actually changes the text.

**Windows:** both fixes are in the shared code Windows uses too, but no Windows build has been made since 1.2.4. Until one is, the Windows download remains 1.2.4.

## [1.2.6] — 2026-09-27

- **The menu's About item no longer shows the version.** It reads just *About Wend*; the version is in the About window it opens.
- **The About window has the standard layout:** name, version and copyright. The separate *Created by* line is gone, since the copyright line already names the author.

**Windows:** the same changes are in the source for Windows, but no Windows build has been made since 1.2.4. Until one is, the Windows download remains 1.2.4.

## [1.2.5] — 2026-09-26

- **Report a Problem, from the menu.** When something goes wrong, choose *Report a Problem…*, say what happened — *I had to press ⇧⇧ twice*, *The text didn't convert at all*, *Another bug*, or *An idea or a suggestion* — describe it, and click *Save Report*. Wend saves a zip to your Downloads folder, named with the date and time to the second, and shows it in Finder. *Save & Email…* does the same and opens a prefilled email to send it with. This replaces *Send Feedback*, which could only inline part of the log into an email.
- **Wend now keeps a short trail of recent events, always.** Each Shift tap with its timing, why a fix converted or declined and on what scores, how long the app took to answer ⌘C, and the app in front. It lives in memory only, is written out only into a report you save, and is cleared when Wend quits. Like the diagnostic log, it never holds any of your text. The point is to explain the "I had to press ⇧⇧ twice" cases: whether the first double-tap wasn't recognised at all, or was recognised and declined by the dictionary.
- **The diagnostic log records more, to the millisecond:** every bare Shift tap and why it did or didn't count, and the reason and scores behind every decision.
- **Fixed: copy, paste and select-all didn't work in Wend's own text fields.** Wend has no menu bar, so ⌘C / ⌘V / ⌘A / ⌘Z had nothing to route through. They work now.
- **Fixed: the diagnostic log file could be readable by other users on the Mac** if it predated the owner-only rule. Wend now tightens it on first write.

**Windows:** the same *Report a Problem…* form and always-on trail are in the source for Windows, but the Windows build for 1.2.5 hasn't been made yet. Until its files are added to this release, the Windows download remains 1.2.4.

## [1.2.4] — 2026-07-30

**Wend now runs on Windows.** Same app, same double-tap Shift, same trick: it reads the keyboard layouts you actually have installed and works out which conversion turns your text into real words. All the conversion and detection logic is the code the Mac has been using — only the parts that talk to the operating system are written twice — so the two behave identically by construction rather than by imitation.

- **Windows build, as an installer or a portable folder.** `Wend-1.2.4-windows-x64.msi` installs per user, so it never asks for an administrator password: Start-menu entry, uninstall entry, and it starts itself when it finishes. `Wend-1.2.4-windows-x64-portable.zip` is the same thing with nothing to install — unzip it anywhere and run `Wend.exe`, which is the answer for machines whose policy refuses installers.
- **No permission grant needed on Windows.** There is no counterpart of the macOS Accessibility prompt; it simply works once it's running. Layouts come from the ones you've added under Settings ▸ Time & language, and the tray menu carries the same controls as the menu-bar menu on the Mac — Fix Selection, Switch Layout After Fix, Launch at Login, Enable Diagnostic Logging, Send Feedback, About.
- **Two differences worth knowing about on Windows.** Detection needs a spell-check dictionary for each language you convert *into*, and Windows doesn't install them all by default — add them under Language options. And text in a window running as administrator can't be fixed unless Wend is too; Windows blocks the keystrokes, so Wend beeps and says so in the log rather than appearing to do nothing.
- **Password fields are less protected on Windows than on macOS.** macOS exposes a system-wide secure-input flag that Wend refuses to touch. Windows has no equivalent, so Wend can only recognise a classic Windows password box — one inside a browser or an Electron app is invisible to it. Wend still never writes your text to disk, and the clipboard it borrows is marked to stay out of clipboard history and off the cloud clipboard.
- **Fixed (Windows): double-tapping Shift could type a stray `c` and destroy the selection.** In Chrome, Edge, VS Code and other Chromium-based apps, the copy Wend synthesizes arrived as a plain character instead of Ctrl+C — so a `c` replaced whatever you had selected, and the log recorded only that nothing was captured. Wend now paces the keystrokes it sends so the modifier is unmistakable, and waits for any key you're still holding to come up first.

macOS is unchanged in this release — no macOS code was touched, and 1.2.4 behaves exactly as 1.2.3 did there.

## [1.2.3] — 2026-07-30

- **A fix that has nothing to work on now says so.** Double-tapping Shift with nothing selected — most often straight after a successful fix, since pasting the result clears the selection — did nothing at all, with no sound and nothing in the diagnostic log to explain it. It now beeps, and the log names the reason instead of leaving you to infer it from a missing line. Password fields stay silent on purpose, and so does a conversion Wend declined, because fixing again within two seconds is the intended next step there.

- **The menu bar menu now shows which version is running** — the *About Wend* item reads *About Wend 1.2.3*. Reporting a problem no longer means opening the About panel to find out what you're running. The About panel itself now shows the version alone too, without the build number after it.
- **Fixed: text no dictionary recognises now converts on the first double-tap.** Words like `gdut` (on the way to *GDUtility*), acronyms, and search fragments read as nothing in any of your languages, so the fix used to decline and you had to double-tap Shift a second time to force it. When the text isn't a word in *any* installed language there is nothing for the dictionary to weigh, so it now converts straight away. Fixing again converts it back, so an unwanted conversion costs one more double-tap. Text that does contain real words is unchanged — it still takes the second double-tap to override.
- **Fixed: installing an upgrade appeared to change nothing.** The installer copied the new app but left the old copy running, and because a copy was already running, the post-install launch just brought that old process to the front — so you kept using the previous version until the next login. The installer now quits the running copy before installing (asking it to quit first, so it shuts down cleanly), then launches the new one.

## [1.2.2] — 2026-07-23

- **Fix it anyway: double-tap Shift again to force a conversion.** Some text can't be recognised as words at all — a half-typed word (`argenti` on the way to *Argentina*), a search fragment, a name no dictionary carries — so Wend used to decline and appear to do nothing. Now, fixing again within 2 seconds of a rejected attempt converts the text regardless of what the dictionary thinks. The first attempt is unchanged, so nothing converts by accident.
- **Fixed: lowercase proper nouns were never recognised.** macOS's spell checker accepts `Argentina` but rejects `argentina`, and layout conversion can only reproduce the capitalisation you typed — so countries, cities, names and months were invisible to detection. Words are now checked capitalised as well as as-typed.
- **Fixed: installing an older build silently did nothing.** The installer marked the app version-checked, so installing over a newer copy skipped the app entirely while still reporting success. Installers now always install the version they contain.

## [1.2.1] — 2026-07-23

- **Fixed: the fix silently did nothing on some short two-word selections.** When the converted text scored exactly as well as what you typed — one recognized word on each side, e.g. `re ehcbv` → `רק קיבנה` — Wend required a strict improvement and gave up. Invoking the fix is an explicit "this is wrong", so a tie now converts. Text that already reads perfectly is still left untouched, and a conversion is never a step backwards.
- **Fixed: line breaks were lost when fixing multi-line text in web editors.** Google Chat's compose box hands the clipboard a *flattened* plain-text copy — line breaks replaced by spaces — while keeping the real structure in the clipboard's HTML flavor. Wend read only the plain text, so the break was gone before conversion even started. It now reads the HTML flavor when one is present and recovers the line structure from it, and offers an HTML flavor of its own (using `<br>`) when pasting multi-line text back. As a safeguard, the HTML version of a selection is used only when it matches the plain text on everything except whitespace, so it can restore line breaks but never change your text. Single-line fixes and plain-text fields are unaffected.
- Diagnostic log now records the line-break count (`nl=`) alongside the length, so a lost line break can be pinned to Wend or to the receiving app. Counts only — still no text content.

## [1.2.0] — 2026-07-01

Privacy & security hardening (from a full security review).

- **Password & secure fields are left alone** — Wend detects secure input (`IsSecureEventInputEnabled`) and won't copy or convert a focused password field.
- **The diagnostic log no longer records any of your text** — only operational metadata — and the log file is created private (owner-only, `0600`).
- **Diagnostic logging is now opt-in** (off by default) via an *Enable Diagnostic Logging* menu toggle, and the log is size-capped (512 KB).
- **"Include recent log" in Send Feedback is now opt-in** (off by default).
- **More robust clipboard handling** — the original clipboard is always restored (even under teardown), and Wend's clipboard writes are marked concealed/transient so clipboard managers skip them.
- Added a one-shot signed + notarized release script that refuses to emit an unsigned artifact.

## [1.1.0] — 2026-06-30

- **Accessibility status in the menu** — the menu-bar menu shows whether Accessibility access is granted, with a one-click shortcut to System Settings; it clears automatically once granted.
- **Control-panel window on relaunch** — relaunching Wend (e.g. double-clicking it in `/Applications`), or when the menu-bar icon is hidden by overflow or the notch, opens a small window mirroring every control, so Wend always has a reachable home.
- **Send Feedback** — a new *Send Feedback…* item opens a prefilled email (Gmail compose) with a type, message, and auto-collected diagnostics.

## [1.0.0] — 2026-06-30

- Initial release. Fix text typed in the **wrong keyboard layout** on macOS: select it and **double-tap Shift**.
- Works for **any** keyboard layout installed on the machine (Hebrew, Arabic, German, …) — read at runtime, no per-language code.
- Menu-bar app (no Dock icon); requires Accessibility; auto-enables Launch at Login on first run.
- Signed with Developer ID and notarized; ships as a `.pkg` installer.
- Requirements: Apple Silicon, macOS 13+.

[1.3.0]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.3.0
[1.2.10]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.10
[1.2.9]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.9
[1.2.8]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.8
[1.2.7]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.7
[1.2.6]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.6
[1.2.5]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.5
[1.2.4]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.4
[1.2.3]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.3
[1.2.2]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.2
[1.2.1]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.1
[1.2.0]: https://github.com/nachum-shmilovitz-66/wend/releases/tag/v1.2.0
[1.1.0]: https://github.com/nachum-shmilovitz-66/wend/tree/v1.1.0
[1.0.0]: https://github.com/nachum-shmilovitz-66/wend/tree/v1.0.0
