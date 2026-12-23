// App (Windows): the tray icon, its menu, and the hidden window everything else hangs off.
// The counterpart of the macOS AppDelegate's status item.
//
// Wend has no window of its own, by design — the same shape as the macOS menu-bar app. The
// window created here is never shown; it exists because the clipboard is opened against an
// owner window, a low-level hook needs somewhere to post to, and a tray icon delivers its
// notifications as window messages.
//
// That window is top-level and findable by class name, because a second launch has to find the
// copy already running — and so, therefore, can anything else in the session, which can then
// post to it. The two messages that actually act on the user's text carry a per-run value that
// has to match, so being able to name the window is not enough to drive it. Moving them to a
// message-only window instead does *not* work, however it reads: FindWindow returns those too
// (measured, not assumed). Nothing here crosses a privilege boundary either way — a process
// running as this user could synthesize the keystrokes itself — Wend simply declines to be the
// more convenient way to do it.

import WinSDK
import Foundation
import KeyLayoutCore

private let windowClassName = "WendHiddenWindow"

private let messageFix = UINT(WM_APP + 1)
private let messageTray = UINT(WM_APP + 2)
/// Sent by a second launch to the copy already running.
private let messageReopen = UINT(WM_APP + 3)
/// An update check has ended. Carries nothing: UpdateChecker holds the outcome.
private let messageUpdateChecked = UINT(WM_APP + 4)

/// NIN_BALLOONUSERCLICK, a macro (WM_USER + 5) the importer drops.
private let balloonClicked = UINT(WM_USER) + 5

/// Accompanies every `messageFix`, and has to match for it to be acted on. Fresh each run and
/// never leaves the process, so it is not something another process can arrive at. Same idea as
/// `wendInjectedSignature`, which marks Wend's own keystrokes for its own hook — except that one
/// only has to be distinctive, and this one has to be unguessable.
private let fixCookie = WPARAM.random(in: 1...WPARAM.max)

/// Likewise unguessable, and for the same reason: a WM_TIMER carries the timer id as its wParam,
/// so a fixed id would leave the delayed fix drivable by anything that could post one.
private let fixDelayTimer = UINT_PTR.random(in: 1...UINT_PTR.max)

/// Looks every quarter of an hour whether an update check is due. Posting one by hand achieves
/// nothing, since the check itself decides, so a fixed id is fine. It can't be fixDelayTimer's.
private let updateTimer: UINT_PTR = fixDelayTimer == 1 ? 2 : 1

private enum Command: UINT {
    case fix = 1
    case switchAfterFix
    case launchAtLogin
    case logging
    case report
    case about
    case checkForUpdates
    case automaticUpdates
    case openUpdate
    case quit
}

private let switchAfterFixKey = "switchInputSourceAfterFix"

final class App {
    /// The window procedure is a bare C function pointer and can capture nothing, so the one
    /// App instance has to be reachable without one.
    static var shared: App?

    private var window: HWND?
    private var controller: FixController?
    private let hotkeys = HotkeyManager()
    private let reportWindow = ReportWindow()
    private let updates = UpdateChecker()
    /// Whether the balloon last shown was the update notice, so clicking another does nothing.
    private var balloonOffersUpdate = false
    private let launchedAt = Date()
    private var trayIcon: NOTIFYICONDATAW?
    private var instanceMutex: HANDLE?
    /// How long a WM_COMMAND is accepted for — see showMenu. Nil until the first menu opens.
    private var menuCommandsAcceptedUntil: Date?

    // MARK: - Lifecycle

    func run() -> Int32 {
        guard claimSingleInstance() else { return 0 }
        guard createWindow() else { return 1 }
        guard let window else { return 1 }

        let controller = FixController(window: window)
        controller.switchInputSourceAfterFix = Settings.bool(switchAfterFixKey, default: true)
        self.controller = controller

        LaunchAtLogin.enableOnFirstRun()   // before the menu, so its checkmark is correct
        addTrayIcon()

        Log.write("launch version=\(Version.short)")
        controller.prepare()

        ReportWindow.shared = reportWindow
        reportWindow.recipient = "nachumsh2@gmail.com"
        reportWindow.diagnostics = { [weak self] in self?.diagnostics() ?? "" }
        reportWindow.saveReport = { [weak self] kind, details in
            guard let self else { throw ReportFailure("Wend is shutting down") }
            return try self.saveProblemReport(kind: kind, details: details)
        }

        hotkeys.targetWindow = window
        hotkeys.triggerMessage = messageFix
        hotkeys.triggerCookie = fixCookie
        hotkeys.start()

        updates.targetWindow = window
        updates.finishedMessage = messageUpdateChecked
        updates.announce = { [weak self] title, text in
            self?.showBalloon(title: title, text: text, offersUpdate: true)
        }
        SetTimer(window, updateTimer, 15 * 60 * 1000, nil)
        updates.checkIfDue()

        return messageLoop()
    }

    /// A second launch shouldn't start a second Wend. It asks the copy already running to
    /// re-assert its tray icon and say hello instead — the Windows counterpart of the macOS
    /// reopen behaviour, and the answer to the icon having been buried in the overflow area.
    private func claimSingleInstance() -> Bool {
        instanceMutex = withWide("Local\\WendSingleInstance") { CreateMutexW(nil, true, $0) }
        guard GetLastError() == DWORD(ERROR_ALREADY_EXISTS) else { return true }

        if let existing = withWide(windowClassName, { FindWindowW($0, nil) }) {
            PostMessageW(existing, messageReopen, 0, 0)
        }
        return false
    }

    private func createWindow() -> Bool {
        let instance = GetModuleHandleW(nil)
        var registered = false
        withWide(windowClassName) { className in
            var windowClass = WNDCLASSEXW()
            windowClass.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            windowClass.lpfnWndProc = windowProcedure
            windowClass.hInstance = instance
            windowClass.lpszClassName = className
            registered = RegisterClassExW(&windowClass) != 0
        }
        guard registered else { return false }

        // Top-level but never shown: the style omits WS_VISIBLE, and WS_EX_TOOLWINDOW keeps it
        // out of the taskbar and the Alt-Tab list. A message-only window (HWND_MESSAGE) would be
        // the tidier fit for something that only receives messages, except that a second launch
        // has to find this one by class name. It would not hide it from anything either — a
        // message-only window is still returned by FindWindow — which is why the fix messages
        // carry a cookie instead of relying on the window being hard to reach.
        window = withWide(windowClassName) { className in
            withWide("Wend") { title in
                CreateWindowExW(DWORD(WS_EX_TOOLWINDOW), className, title, 0,
                                0, 0, 0, 0, nil, nil, instance, nil)
            }
        }
        return window != nil
    }

    private func messageLoop() -> Int32 {
        var message = MSG()
        // GetMessage also returns -1 on error, but the overlay maps its BOOL to Bool and drops
        // that case. It needs an invalid window handle or message filter to happen, and this
        // call passes neither, so there is nothing lost here.
        while GetMessageW(&message, nil, 0, 0) {
            // The report form is an ordinary window of plain controls; IsDialogMessage gives it
            // Tab, arrow keys in the radio group, Enter for Save Report and Esc for Cancel.
            if let form = reportWindow.window, IsWindowVisible(form), IsDialogMessageW(form, &message) {
                continue
            }
            TranslateMessage(&message)
            DispatchMessageW(&message)
        }
        return Int32(message.wParam)
    }

    // MARK: - Messages

    /// Returns nil for anything it doesn't handle, so the caller can fall through to
    /// DefWindowProc.
    fileprivate func handle(
        window: HWND?,
        message: UINT,
        wParam: WPARAM,
        lParam: LPARAM
    ) -> LRESULT? {
        switch message {
        // Both of the messages that run a fix are gated on a value only this process knows, so
        // finding the window is not enough to drive it. A mismatch is dropped rather than
        // logged: the log is opt-in and something posting these in a loop should not be able to
        // fill it.
        case messageFix:
            guard wParam == fixCookie else { return nil }
            Log.write("double-shift trigger")
            controller?.performFix()
            return 0

        case UINT(WM_TIMER) where wParam == WPARAM(updateTimer):
            updates.checkIfDue()
            return 0

        case messageUpdateChecked:
            updates.finish()
            return 0

        case UINT(WM_TIMER):
            guard wParam == fixDelayTimer else { return nil }
            KillTimer(window, fixDelayTimer)
            controller?.performFix()
            return 0

        // Only in the window around the user opening the tray menu — see showMenu. Without this
        // the cookie above buys nothing: WM_COMMAND carries `.fix`, which reaches the same
        // performFix by asking Wend to start the timer itself.
        case UINT(WM_COMMAND):
            guard let until = menuCommandsAcceptedUntil, Date() < until else { return nil }
            perform(command: Command(rawValue: UINT(wParam & 0xFFFF)))
            return 0

        case messageReopen:
            // The icon may have been lost rather than merely hidden; re-adding is cheap and
            // covers both. Never silently do nothing — same rule as WND-3 on macOS.
            addTrayIcon()
            showBalloon(title: "Wend is running", text: "Select text and double-tap Shift to fix it.")
            return 0

        case messageTray:
            let event = UINT(lParam & 0xFFFF)
            if event == UINT(WM_LBUTTONUP) || event == UINT(WM_RBUTTONUP) {
                showMenu()
            } else if event == balloonClicked, balloonOffersUpdate {
                balloonOffersUpdate = false
                updates.openAvailableRelease()
            }
            return 0

        case UINT(WM_DESTROY):
            PostQuitMessage(0)
            return 0

        default:
            return nil
        }
    }

    private func perform(command: Command?) {
        guard let command else { return }
        switch command {
        case .fix:
            performFixSoon()

        case .switchAfterFix:
            guard let controller else { return }
            controller.switchInputSourceAfterFix.toggle()
            Settings.setBool(switchAfterFixKey, controller.switchInputSourceAfterFix)

        case .launchAtLogin:
            LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)

        case .logging:
            Log.isEnabled.toggle()

        case .report:
            reportWindow.show()

        case .about:
            showAbout()

        case .checkForUpdates:
            updates.check()

        case .automaticUpdates:
            updates.isAutomatic.toggle()

        case .openUpdate:
            updates.openAvailableRelease()

        case .quit:
            quit()
        }
    }

    /// Let the menu dismiss and the previous app regain focus before we synthesize Ctrl+C —
    /// otherwise the copy targets nothing and the fix no-ops.
    private func performFixSoon() {
        Log.write("menu fix")
        SetTimer(window, fixDelayTimer, 200, nil)
    }

    private func quit() {
        Log.flush()   // disk writes are queued; don't lose the last lines on the way out
        hotkeys.stop()
        removeTrayIcon()
        if let window { DestroyWindow(window) }
    }

    // MARK: - Tray icon

    private func addTrayIcon() {
        guard let window else { return }
        var data = NOTIFYICONDATAW()
        data.cbSize = DWORD(MemoryLayout<NOTIFYICONDATAW>.size)
        data.hWnd = window
        data.uID = 1
        data.uFlags = UINT(NIF_ICON | NIF_MESSAGE | NIF_TIP)
        data.uCallbackMessage = messageTray
        data.hIcon = loadTrayIcon()
        setWideField(&data.szTip, "Wend")

        // NIM_ADD fails if the icon is already there, in which case the modify is the one that
        // matters — the reopen path goes through here too.
        if !Shell_NotifyIconW(DWORD(NIM_ADD), &data) {
            Shell_NotifyIconW(DWORD(NIM_MODIFY), &data)
        }
        trayIcon = data
    }

    private func removeTrayIcon() {
        guard var data = trayIcon else { return }
        Shell_NotifyIconW(DWORD(NIM_DELETE), &data)
        trayIcon = nil
    }

    private func showBalloon(title: String, text: String, offersUpdate: Bool = false) {
        guard var data = trayIcon else { return }
        balloonOffersUpdate = offersUpdate
        data.uFlags = UINT(NIF_INFO)
        setWideField(&data.szInfoTitle, title)
        setWideField(&data.szInfo, text)
        Shell_NotifyIconW(DWORD(NIM_MODIFY), &data)
    }

    /// Wend.ico beside the executable when the packaged build ships one, otherwise the stock
    /// application icon. A tray app with no icon is an app the user can't reach, so this never
    /// fails hard.
    private func loadTrayIcon() -> HICON? {
        let executable = URL(fileURLWithPath: LaunchAtLogin.command.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
        let icon = executable.deletingLastPathComponent().appendingPathComponent("Wend.ico")
        if FileManager.default.fileExists(atPath: icon.path) {
            let loaded = withWide(icon.path) {
                LoadImageW(nil, $0, UINT(IMAGE_ICON), 0, 0,
                           UINT(LR_LOADFROMFILE | LR_DEFAULTSIZE))
            }
            // LoadImage hands back the generic HANDLE for every image type; with IMAGE_ICON
            // asked for, it is an HICON.
            if let loaded { return loaded.assumingMemoryBound(to: HICON__.self) }
        }
        // IDI_APPLICATION is MAKEINTRESOURCE(32512), a macro the importer drops.
        return LoadIconW(nil, UnsafePointer<WCHAR>(bitPattern: 32512))
    }

    // MARK: - Menu

    private func showMenu() {
        guard let window, let controller, let menu = CreatePopupMenu() else { return }
        defer { DestroyMenu(menu) }

        // Only once a check has found a newer version. First, so it can't be missed.
        if let version = updates.available?.version {
            append(menu, .openUpdate, "Wend \(version) Is Available: Open Release Page…")
            appendSeparator(menu)
        }
        append(menu, .fix, "Fix Selection  (Shift Shift)")
        appendSeparator(menu)
        append(menu, .switchAfterFix, "Switch Layout After Fix",
               checked: controller.switchInputSourceAfterFix)
        append(menu, .launchAtLogin, "Launch at Login", checked: LaunchAtLogin.isEnabled)
        append(menu, .automaticUpdates, "Check for Updates Automatically", checked: updates.isAutomatic)
        append(menu, .logging, "Enable Diagnostic Logging", checked: Log.isEnabled)
        append(menu, .report, "Report a Problem…")
        appendSeparator(menu)
        // No version on this row: the About box shows it, and reports carry it too.
        append(menu, .about, "About Wend")
        append(menu, .checkForUpdates, updates.isBusy ? "Checking for Updates…" : "Check for Updates…",
               enabled: !updates.isBusy)
        appendNote(menu, updates.summary)
        appendSeparator(menu)
        append(menu, .quit, "Quit Wend")

        var point = POINT()
        GetCursorPos(&point)
        // A tray menu that isn't owned by the foreground window doesn't dismiss when the user
        // clicks away from it; this is the documented workaround.
        SetForegroundWindow(window)
        // Bracket the interval in which a WM_COMMAND from this menu can legitimately arrive;
        // outside it the handler drops the message, which is what closes the last way in on the
        // one window another process can find.
        //
        // The trailing second is not slack for its own sake. TrackPopupMenu pumps the menu
        // itself and returns once it closes, but whether the selection arrives inside that pump
        // or as a message posted to land just after it returns is not something this codebase
        // can currently claim to know — and a gate that guessed wrong would silently stop every
        // menu item working. Admitting both costs an attacker having to hit a one-second window
        // that opens only when the user themselves opened the menu.
        menuCommandsAcceptedUntil = .distantFuture
        TrackPopupMenu(menu, UINT(TPM_RIGHTBUTTON), point.x, point.y, 0, window, nil)
        menuCommandsAcceptedUntil = Date().addingTimeInterval(1)
        PostMessageW(window, UINT(WM_NULL), 0, 0)
    }

    private func append(_ menu: HMENU, _ command: Command, _ title: String, checked: Bool = false,
                        enabled: Bool = true) {
        let flags = UINT(MF_STRING) | UINT(checked ? MF_CHECKED : MF_UNCHECKED)
            | UINT(enabled ? MF_ENABLED : MF_GRAYED)
        _ = withWide(title) { AppendMenuW(menu, flags, UINT_PTR(command.rawValue), $0) }
    }

    /// A greyed row that only says something.
    private func appendNote(_ menu: HMENU, _ text: String) {
        _ = withWide(text) { AppendMenuW(menu, UINT(MF_STRING) | UINT(MF_GRAYED), 0, $0) }
    }

    private func appendSeparator(_ menu: HMENU) {
        AppendMenuW(menu, UINT(MF_SEPARATOR), 0, nil)
    }

    // MARK: - About

    private func showAbout() {
        // Laid out like the macOS About panel. The copyright matches NSHumanReadableCopyright
        // in Packaging/Info.plist and LegalCopyright in scripts/stamp_resources.py.
        let text = """
            Wend
            Version \(Version.short)

            Fix text typed in the wrong keyboard layout.
            Select it and double-tap Shift.

            © 2026 Nachum Shmilovitz
            """
        _ = withWide(text) { body in
            withWide("About Wend") { title in
                MessageBoxW(nil, body, title, UINT(MB_OK | MB_ICONINFORMATION))
            }
        }
    }

    // MARK: - Problem reports

    private func saveProblemReport(kind: ReportKind, details: String) throws -> String {
        Log.write("report requested: \(kind.tag)")   // lands in the trail it's about to save
        guard let folder = ProblemReport.downloadsFolder() else {
            throw ReportFailure("Couldn't find your Downloads folder.")
        }
        let report = ProblemReport(kind: kind, details: details, facts: reportFacts())
        let path = try report.save(inFolder: folder)
        Log.write("report saved")
        return path
    }

    /// Everything a report reader needs to know about this Wend and this PC, as it stands when
    /// the report is saved. Settings, ids and counts — nothing the user typed.
    private func reportFacts() -> String {
        let uptime = Int(Date().timeIntervalSince(launchedAt))
        let provider = InputSourceProvider()
        let current = provider.currentLayoutID()
        let layoutLines = provider.installedLayouts().map { l in
            "\(l.id == current ? "*" : " ") \(l.id)  \"\(l.localizedName)\"  lang=\(l.languageCode ?? "none")"
        }
        let dictionaries = SpellWordValidator.installedDictionaries().sorted().joined(separator: ", ")
        let onOff: (Bool) -> String = { $0 ? "on" : "off" }
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif

        return """
            -- Wend --
            Version:            \(Version.short)
            Executable:         \(Self.withoutUserName(LaunchAtLogin.command))
            Running for:        \(uptime / 3600)h \(uptime / 60 % 60)m \(uptime % 60)s (pid \(GetCurrentProcessId()))
            Switch after fix:   \(onOff(controller?.switchInputSourceAfterFix ?? false))
            Launch at Login:    \(onOff(LaunchAtLogin.isEnabled))
            Disk log (opt-in):  \(onOff(Log.isEnabled))
            Automatic updates:  \(onOff(updates.isAutomatic)). \(updates.summary)

            -- Windows --
            Windows:            \(windowsVersion()) (\(architecture))
            Locale:             \(Locale.current.identifier), time zone \(TimeZone.current.identifier)

            -- Trigger windows --
            Double-tap:         \(hotkeys.doubleTapInterval) ms, release to release
            Max tap hold:       \(hotkeys.maximumHold) ms
            Force window:       \(Int((controller?.forceWindow ?? 0) * 1000)) ms after a declined fix

            -- Keyboard layouts (* = current) --
            \(layoutLines.joined(separator: "\n"))

            -- Spell-check dictionaries --
            \(dictionaries.isEmpty ? "(none)" : dictionaries)
            """
    }

    /// A path with the profile folders written as their variables, so a per-user install's
    /// path doesn't carry the Windows user name into a report that may be emailed.
    private static func withoutUserName(_ path: String) -> String {
        let env = ProcessInfo.processInfo.environment
        for variable in ["LOCALAPPDATA", "APPDATA", "USERPROFILE"] {
            guard let prefix = env[variable], !prefix.isEmpty,
                  path.lowercased().hasPrefix(prefix.lowercased()) ||
                  path.lowercased().hasPrefix("\"" + prefix.lowercased())
            else { continue }
            let quoted = path.hasPrefix("\"")
            let rest = path.dropFirst(prefix.count + (quoted ? 1 : 0))
            return (quoted ? "\"" : "") + "%\(variable)%" + rest
        }
        return path
    }

    /// Short diagnostics for a report email, so reports are actionable.
    private func diagnostics() -> String {
        let layouts = InputSourceProvider().installedLayouts()
            .map(\.localizedName)
            .joined(separator: ", ")
        // The log path rather than the log: the macOS build only inlines the log behind an
        // explicit checkbox, and naming the file keeps that choice with the user while still
        // making it findable.
        return """
            Wend \(Version.short)
            Windows: \(windowsVersion())
            Layouts: \(layouts)
            Logging: \(Log.isEnabled ? "on" : "off") (\(Log.url?.path ?? "unavailable"))
            """
    }

    private func windowsVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }
}

private let windowProcedure: WNDPROC = { window, message, wParam, lParam in
    if let handled = App.shared?.handle(window: window, message: message,
                                        wParam: wParam, lParam: lParam) {
        return handled
    }
    return DefWindowProcW(window, message, wParam, lParam)
}

/// A report that couldn't be saved, with the reason the user is shown. LocalizedError, so the
/// form's `localizedDescription` reads this reason rather than a generic "error 1".
private struct ReportFailure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}
