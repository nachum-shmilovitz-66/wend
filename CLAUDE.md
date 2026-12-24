# Wend — working notes

## Issue tracking

Work items live in **GitHub Issues** in this repository, since 2026-12-24:
https://github.com/nachum-shmilovitz-66/wend/issues. Don't create new tickets in Jira.

The repository is public, so keep private details out of issues: names of computers, user
accounts, local paths, and anything not announced yet.

The link between the two is the issue number in the commit subject:

    Add force-convert on repeat trigger (#18)

A `commit-msg` hook enforces this. Enable it once per clone:

    git config core.hooksPath .githooks

Merges, reverts and `fixup!`/`squash!` commits are exempt; `--no-verify` bypasses it.

`WND-n` in older commits, the changelog and the docs is the ticket's number in the earlier Jira
project, and the hook still accepts it. Most tickets open on 2026-12-24 were copied to
GitHub with that number in the title, for example "[WND-40] …"; the others are only in Jira.

Close the loop after a fix: update the issue, and name the commit and released version
in it.

## Releases

`scripts/release.sh` is the only supported path. It builds, signs with Developer ID,
notarizes, staples, and refuses to emit an unsigned or un-notarized artifact.

    SIGN_IDENTITY="Developer ID Application: Nachum Shmilovitz (96Y4LX7FVB)" \
    PKG_SIGN_IDENTITY="Developer ID Installer: Nachum Shmilovitz (96Y4LX7FVB)" \
      bash scripts/release.sh

The version lives in `scripts/package.sh` (`SHORT_VERSION` / `BUILD_VERSION`) — bump it
before releasing, and add a `CHANGELOG.md` entry with a matching link reference.

`dist/` is gitignored; the `.pkg` ships as a GitHub release asset, not in the tree.

On Windows, `scripts/make_setup_win.ps1` is the equivalent of `make_pkg.sh` — it stages via
`package_win.ps1` into `.build/win-stage/` and emits two artifacts into `dist/`: a per-user
`.msi`, and a portable `.zip` for hosts that refuse it (a non-admin account on a Server SKU
is one, by SKU default rather than policy). The icon and version are stamped into the exe as
PE resources after the link, since SwiftPM can't compile a resource script.

Both scripts read the version from `scripts/package.sh`, so there is one source for both
platforms — but `Sources/WendWin/Version.swift` has to be bumped alongside it, and they
refuse to build when the two disagree.

### Every artifact names its platform

One release now carries both platforms' downloads in a single list, where `Wend-1.2.4.pkg`
next to `Wend-1.2.4-x64.msi` tells a visitor nothing about which one is theirs — `.pkg` and
`.msi` are only obvious to someone who already knows. So the platform goes in the filename:

    Wend-<version>-macOS.pkg                    Wend-<version>-windows-x64.msi
    Wend-<version>-macOS.dmg                    Wend-<version>-windows-x64-portable.zip

    Wend-<version>-SHA256SUMS.txt               (one file, covers both platforms)

The word, not a parenthesis: `(mac)` and `(windows)` read well in a browser but come back as
`%28mac%29` in the download URL, and PowerShell treats parentheses as syntax, so the
`Get-FileHash` line in the release notes would need quoting to work.

This applies to whichever platform is being packaged, so a change here belongs on both sides
in the same commit — `make_pkg.sh` / `make_dmg.sh` / `release.sh` on macOS,
`make_setup_win.ps1` on Windows. Renaming one platform's artifacts and not the other's is
worse than the original problem, because then the naming looks deliberate and still doesn't
say which is which.

**Still no signing on Windows** (WND-27): the MSI is unsigned, so SmartScreen warns. There
is no `release.sh` counterpart yet either.

## Platforms

`Package.swift` selects the app target by **host OS**: `Wend` (AppKit) on macOS, `WendWin`
(Win32 + the `CWinSpell` C shim) on Windows. Both build the product name `Wend`, so
`swift build` / `swift run Wend` are the same commands either side. Neither platform can
compile the other's sources, so a change to one is untested by the other's CI — when you
touch behaviour that both share, change both layers or say plainly that you didn't.

`KeyLayoutCore` is the only code both use. Keep it free of AppKit *and* WinSDK.

**A platform fix stays in that platform's layer, and must be flagged as such.** Before making
a change, say which side it lands on:

- `Sources/Wend/` or `Sources/WendWin/` — one platform only. State that the other is
  untouched, so nobody has to diff it to find out.
- `Sources/KeyLayoutCore/`, `Package.swift`, `Tests/`, `Packaging/`, `scripts/` — **shared**.
  Say so out loud, every time. These reach both platforms, only one of them can be built on
  any given machine, and an unflagged shared change is a change nobody has compiled.

This runs both ways: don't fix a Windows symptom in shared code when the Windows layer can
carry it, and don't reach into `WendWin` for something the Mac needs. Where a fault is genuinely
common to both — Core logic, or a behaviour the two layers are meant to mirror — fix both sides
or say plainly which one you left alone and why.

## Tests

`swift test` after every code change, not only at the end of a task.

Core logic lives in `KeyLayoutCore` and is platform-agnostic and unit-tested. The platform
targets (`Wend`, `WendWin`) have no test target — verify changes there against the real API in
a scratch script, or in the running app via the diagnostic log.

On Windows the toolchain is the swift.org one plus Visual Studio Build Tools; build from a
developer command prompt. `--dump-layouts` also prints the installed spell-check
dictionaries, which is usually the answer when every conversion scores zero.

## Diagnostic log

`~/Library/Logs/Wend.log` on macOS (created 0600); `%LOCALAPPDATA%\Wend\Wend.log` on Windows,
where the profile ACL already restricts it to the user. Opt-in via the menu, off by default,
size-capped.

It records **metadata only — never any substring of the user's text**. Keep it that way:
lengths, counts, scores, and fixed strings are fine; anything derived from the content is
not.

Every log line also goes to an **in-memory trail** (last 2000 lines) that is always on,
whatever the opt-in says. It is never written to disk except inside a "Report a Problem…"
zip the user saves to Downloads, and it is gone when Wend quits. Same metadata-only rule. The
report's kinds, file name, wording and zip format live in `KeyLayoutCore`
(`ProblemReportFormat.swift`, `ZipWriter.swift`) so both platforms' reports read the same.
