// UpdateChecker (Windows): the counterpart of the macOS UpdateChecker. Looks for a newer Wend on
// GitHub, by itself (at start and once a day, unless the user turns that off) and whenever the
// user chooses "Check for Updates…".
//
// These checks are the only network requests Wend makes. Each one reads the public releases
// list; nothing about the user or their text is sent, only Wend's version in the User-Agent.
//
// The request runs on a background queue, because the message-loop thread owns the keyboard hook
// and Windows removes a hook whose thread stops answering. The outcome comes back as a posted
// message. That message carries nothing: the outcome waits here, so one posted by another
// process finds nothing to act on.

import WinSDK
import Foundation
import KeyLayoutCore
import CWinHTTP

final class UpdateChecker {
    /// The window that `finishedMessage` is posted to; App then calls `finish()`.
    var targetWindow: HWND?
    var finishedMessage: UINT = 0
    /// Shows the notice for a newer version found by an automatic check.
    var announce: (_ title: String, _ text: String) -> Void = { _, _ in }

    /// True while a check the user asked for is running, so the menu item can say it's busy.
    private(set) var isBusy = false
    /// The newer release found by the last check that got an answer.
    private(set) var available: AvailableRelease?

    private var schedule: UpdateSchedule
    private var isChecking = false

    private let lock = NSLock()
    private var pendingOutcome: UpdateOutcome?   // guarded by `lock`

    private static let automaticKey = "automaticUpdateChecks"
    private static let lastAnswerKey = "lastUpdateCheck"
    private static let announcedKey = "announcedUpdateVersion"

    init() {
        // Seconds since 1970, as text.
        let saved = Settings.string(Self.lastAnswerKey).flatMap { Double($0) }
        schedule = UpdateSchedule(lastAnswer: saved.map { Date(timeIntervalSince1970: $0) })
    }

    /// The menu switch. On by default.
    var isAutomatic: Bool {
        get { Settings.bool(Self.automaticKey, default: true) }
        set {
            Settings.setBool(Self.automaticKey, newValue)
            Log.write("automatic update checks \(newValue ? "on" : "off")")
            checkIfDue()
        }
    }

    /// When the last check was and whether it worked.
    var summary: String {
        schedule.summary { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) }
    }

    /// Called at start and then from a timer.
    func checkIfDue() {
        guard isAutomatic, !isChecking, schedule.isDue(at: Date()) else { return }
        fetch()
    }

    /// The user asked.
    func check() {
        guard !isBusy else { return }
        isBusy = true
        // An automatic check already on its way answers this one too.
        if !isChecking { fetch() }
    }

    /// Opens the page of the newer release.
    func openAvailableRelease() {
        guard let available else { return }
        openOnGitHub(available.pageURL)
    }

    // MARK: - The check

    private func fetch() {
        guard let current = AppVersion(Version.short), let window = targetWindow else {
            isBusy = false
            return
        }
        isChecking = true
        Log.write("update check: asking GitHub, current=\(current) \(isBusy ? "manual" : "automatic")")

        // An HWND isn't Sendable, but posting to one from any thread is what it's for.
        let target = UInt(bitPattern: window)
        let message = finishedMessage
        DispatchQueue.global(qos: .utility).async { [self] in
            let outcome = Self.request(current)
            lock.lock()
            pendingOutcome = outcome
            lock.unlock()
            PostMessageW(HWND(bitPattern: target), message, 0, 0)
        }
    }

    private static func request(_ current: AppVersion) -> UpdateOutcome {
        guard let url = URLComponents(string: UpdateCheck.releasesAPI), let host = url.host else {
            return .failed(reason: "The address to check is invalid.", log: "bad address")
        }
        let path = url.path + (url.query.map { "?" + $0 } ?? "")

        var status: Int32 = 0
        var body: UnsafeMutablePointer<UInt8>?
        var length = 0
        let error = withWide(host) { host in
            withWide(path) { path in
                withWide("Wend/\(current) (Windows)") { agent in
                    withWide("Accept: application/vnd.github+json") { headers in
                        wend_http_get(host, path, agent, headers, &status, &body, &length)
                    }
                }
            }
        }
        defer { wend_http_free(body) }
        guard error == 0 else {
            return .failed(reason: "GitHub couldn't be reached. Check your internet connection. (Error \(error))",
                           log: "network error \(error)")
        }
        let data = body.map { Data(bytes: $0, count: length) } ?? Data()
        return UpdateCheck.outcome(httpStatus: Int(status), body: data,
                                   current: current, platform: .windows)
    }

    /// On the message-loop thread, once `finishedMessage` arrives.
    func finish() {
        lock.lock()
        let outcome = pendingOutcome
        pendingOutcome = nil
        lock.unlock()
        guard let outcome else { return }

        let userIsWaiting = isBusy
        isChecking = false
        isBusy = false

        switch outcome {
        case .failed(_, let log):
            Log.write("update check failed: \(log)")
            schedule.recordFailure(at: Date())   // not saved: it wasn't an answer
        case .status(let status):
            let now = Date()
            schedule.recordAnswer(at: now)
            Settings.setString(Self.lastAnswerKey, String(Int(now.timeIntervalSince1970)))
            if case .available(let release) = status { available = release } else { available = nil }
            Log.write("update check: \(Self.logText(status))")
        }

        if userIsWaiting {
            present(outcome)
        } else if isAutomatic, let available {
            let announced = Settings.string(Self.announcedKey)
            guard UpdateCheck.shouldAnnounce(available.version, lastAnnounced: announced) else { return }
            markAnnounced(available)
            announce("Wend \(available.version) is available",
                     "You have version \(Version.short). Click here to open the release page.")
        }
    }

    private static func logText(_ status: UpdateStatus) -> String {
        switch status {
        case .available(let release): return "available latest=\(release.version)"
        case .upToDate(let release): return "up to date latest=\(release.version)"
        case .aheadOfRelease(let release): return "newer than the latest release latest=\(release.version)"
        case .noRelease: return "no release has a Windows installer"
        }
    }

    private func markAnnounced(_ release: AvailableRelease) {
        Settings.setString(Self.announcedKey, release.version.description)
    }

    // MARK: - Answering a check the user asked for

    private func present(_ outcome: UpdateOutcome) {
        switch outcome {
        case .failed(let reason, _):
            if ask("Couldn't check for updates.\n\n\(reason)\n\nOpen the releases page instead?",
                   icon: MB_ICONWARNING) {
                openOnGitHub(UpdateCheck.releasesPage)
            }

        case .status(.available(let release)):
            markAnnounced(release)
            if ask("Wend \(release.version) is available. You have version \(Version.short).\n\nOpen the release page?",
                   icon: MB_ICONINFORMATION) {
                openOnGitHub(release.pageURL)
            }

        case .status(.upToDate):
            tell("Wend is up to date.\n\nVersion \(Version.short) is the latest version.")

        case .status(.aheadOfRelease(let release)):
            tell("Wend is up to date.\n\nThis is version \(Version.short), newer than the latest release, \(release.version).")

        case .status(.noRelease):
            if ask("None of Wend's published releases has a Windows installer.\n\nOpen the releases page?",
                   icon: MB_ICONINFORMATION) {
                openOnGitHub(UpdateCheck.releasesPage)
            }
        }
    }

    private func tell(_ text: String) {
        _ = messageBox(text, UINT(MB_OK | MB_ICONINFORMATION))
    }

    private func ask(_ text: String, icon: Int32) -> Bool {
        messageBox(text, UINT(MB_YESNO | icon)) == Int32(IDYES)
    }

    private func messageBox(_ text: String, _ style: UINT) -> Int32 {
        withWide(text) { body in
            withWide("Wend") { title in
                // Wend has no window in front, so without this the box can open behind others.
                MessageBoxW(nil, body, title, style | UINT(MB_SETFOREGROUND))
            }
        }
    }

    private func openOnGitHub(_ string: String) {
        guard let url = UpdateCheck.trustedLink(string) else {
            Log.write("update check: refused to open a link outside Wend's releases")
            return
        }
        _ = withWide(url.absoluteString) { address in
            withWide("open") { verb in
                ShellExecuteW(nil, verb, address, nil, nil, Int32(SW_SHOWNORMAL))
            }
        }
    }
}
