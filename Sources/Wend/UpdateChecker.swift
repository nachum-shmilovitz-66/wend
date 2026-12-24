// UpdateChecker (macOS): looks for a newer Wend on GitHub, by itself (at start and once a day,
// unless the user turns that off) and whenever the user chooses "Check for Updates…".
//
// These checks are the only network requests Wend makes. Each one reads the public releases
// list; nothing about the user or their text is sent, only Wend's version in the User-Agent.
//
// A check the user asked for always answers with an alert. An automatic one speaks up only for a
// newer version, in a small panel that doesn't take the keyboard from whatever is being typed,
// once per version. After that the menu row and the control-panel window keep showing it.

import AppKit
import KeyLayoutCore

final class UpdateChecker {
    /// Called when a check starts or ends, a newer version turns up, or the switch changes.
    var onChange: () -> Void = {}

    /// True while a check the user asked for is running, so the menu item can say it's busy.
    private(set) var isBusy = false
    /// The newer release found by the last check that got an answer.
    private(set) var available: AvailableRelease?

    private let currentText: String
    private var schedule: UpdateSchedule
    private var isChecking = false
    private var timer: Timer?
    private let notice = UpdateNoticePanel()

    private static let automaticKey = "automaticUpdateChecks"
    private static let lastAnswerKey = "lastUpdateCheck"
    private static let announcedKey = "announcedUpdateVersion"

    /// `current` is the running marketing version (CFBundleShortVersionString).
    init(current: String) {
        currentText = current
        schedule = UpdateSchedule(lastAnswer: UserDefaults.standard.object(forKey: Self.lastAnswerKey) as? Date)
    }

    /// The Settings switch. On by default.
    var isAutomatic: Bool {
        get { UserDefaults.standard.object(forKey: Self.automaticKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.automaticKey)
            Log.write("automatic update checks \(newValue ? "on" : "off")")
            checkIfDue()
            onChange()
        }
    }

    /// When the last check was and whether it worked.
    var summary: String {
        schedule.summary { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) }
    }

    /// Check now, then look every quarter of an hour whether the next check is due. A short timer
    /// rather than one of 24 hours, because timers stand still while the Mac sleeps.
    func start() {
        let timer = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.checkIfDue() }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkIfDue()
    }

    private func checkIfDue() {
        guard isAutomatic, !isChecking, schedule.isDue(at: Date()) else { return }
        guard let version = AppVersion(currentText) else { return }   // `swift run`: nothing to compare
        fetch(version)
    }

    /// The user asked.
    func check() {
        guard !isBusy else { return }
        guard let version = AppVersion(currentText) else {
            Log.write("update check: this build has no version number")
            show(title: "Can't check for updates",
                 text: "This copy of Wend has no version number, so there is nothing to compare.",
                 offerReleasesPage: true)
            return
        }
        isBusy = true
        onChange()
        // An automatic check already on its way answers this one too.
        if !isChecking { fetch(version) }
    }

    /// Opens the page of the newer release.
    func openAvailableRelease() {
        guard let available else { return }
        notice.close()
        openOnGitHub(available.pageURL)
    }

    // MARK: - The check

    /// No cookies or cache, and an end to the whole request: the request's own timeout only
    /// covers silence, and a check that never ended would block every later one.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    private func fetch(_ version: AppVersion) {
        isChecking = true
        Log.write("update check: asking GitHub, current=\(version) \(isBusy ? "manual" : "automatic")")

        var request = URLRequest(url: URL(string: UpdateCheck.releasesAPI)!,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Wend/\(version) (macOS)", forHTTPHeaderField: "User-Agent")
        // Otherwise URLSession sends the user's own languages.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")

        Self.session.dataTask(with: request) { data, response, error in
            let outcome = Self.evaluate(version, data: data, response: response, error: error)
            DispatchQueue.main.async { self.finish(outcome, current: version) }
        }.resume()
    }

    private static func evaluate(_ current: AppVersion, data: Data?, response: URLResponse?,
                                 error: Error?) -> UpdateOutcome {
        if let error = error as NSError? {
            return .failed(reason: error.localizedDescription,
                           log: "network error \(error.domain) \(error.code)")
        }
        guard let http = response as? HTTPURLResponse, let data else {
            return .failed(reason: "GitHub didn't answer.", log: "no response")
        }
        return UpdateCheck.outcome(httpStatus: http.statusCode, body: data,
                                   current: current, platform: .macOS)
    }

    private func finish(_ outcome: UpdateOutcome, current: AppVersion) {
        let userIsWaiting = isBusy
        isChecking = false
        isBusy = false

        switch outcome {
        case .failed(_, let log):
            Log.write("update check failed: \(log)")
            schedule.recordFailure(at: Date())   // not saved: it wasn't an answer
        case .status(let status):
            schedule.recordAnswer(at: Date())
            UserDefaults.standard.set(schedule.lastAnswer, forKey: Self.lastAnswerKey)
            if case .available(let release) = status { available = release } else { available = nil }
            Log.write("update check: \(Self.logText(status))")
        }
        onChange()

        if userIsWaiting {
            present(outcome, current: current)
        } else if isAutomatic, let available {
            announce(available, current: current)
        }
    }

    private static func logText(_ status: UpdateStatus) -> String {
        switch status {
        case .available(let release): return "available latest=\(release.version)"
        case .upToDate(let release): return "up to date latest=\(release.version)"
        case .aheadOfRelease(let release): return "newer than the latest release latest=\(release.version)"
        case .noRelease: return "no release has a Mac installer"
        }
    }

    // MARK: - What the user sees

    private func announce(_ release: AvailableRelease, current: AppVersion) {
        let announced = UserDefaults.standard.string(forKey: Self.announcedKey)
        guard UpdateCheck.shouldAnnounce(release.version, lastAnnounced: announced) else { return }
        markAnnounced(release)
        notice.show(title: "Wend \(release.version) is available",
                    text: "You have version \(current).") { [weak self] in self?.openAvailableRelease() }
    }

    private func markAnnounced(_ release: AvailableRelease) {
        UserDefaults.standard.set(release.version.description, forKey: Self.announcedKey)
    }

    private func present(_ outcome: UpdateOutcome, current: AppVersion) {
        switch outcome {
        case .failed(let reason, _):
            show(title: "Couldn't check for updates", text: reason, offerReleasesPage: true)

        case .status(.available(let release)):
            markAnnounced(release)
            offerDownload(release, current: current)

        case .status(.upToDate):
            show(title: "Wend is up to date",
                 text: "Version \(current) is the latest version.",
                 offerReleasesPage: false)

        case .status(.aheadOfRelease(let release)):
            show(title: "Wend is up to date",
                 text: "This is version \(current), newer than the latest release, \(release.version).",
                 offerReleasesPage: false)

        case .status(.noRelease):
            show(title: "No Mac release found",
                 text: "None of Wend's published releases has a Mac installer.",
                 offerReleasesPage: true)
        }
    }

    private func offerDownload(_ release: AvailableRelease, current: AppVersion) {
        notice.close()
        let alert = NSAlert()
        alert.messageText = "Wend \(release.version) is available"
        alert.informativeText = "You have version \(current)."
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Release Notes")
        alert.addButton(withTitle: "Later")
        switch runModal(alert) {
        case .alertFirstButtonReturn: openOnGitHub(release.installerURL)
        case .alertSecondButtonReturn: openOnGitHub(release.pageURL)
        default: break
        }
    }

    private func show(title: String, text: String, offerReleasesPage: Bool) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        if offerReleasesPage { alert.addButton(withTitle: "Open Releases Page") }
        if runModal(alert) == .alertSecondButtonReturn { openOnGitHub(UpdateCheck.releasesPage) }
    }

    private func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
        // Accessory (LSUIElement) app: without this the alert opens behind the frontmost app.
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    private func openOnGitHub(_ string: String) {
        guard let url = UpdateCheck.trustedLink(string) else {
            Log.write("update check: refused to open a link outside Wend's releases")
            return
        }
        NSWorkspace.shared.open(url)
    }
}
