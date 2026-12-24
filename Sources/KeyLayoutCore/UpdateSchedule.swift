// UpdateSchedule: when Wend looks for a new version by itself, and what one answer from GitHub
// means. No clock, network or storage of its own, so both platform layers behave the same and
// all of it is unit-tested.

import Foundation

/// When the next automatic check is due: at every start, then a day after GitHub last answered.
/// A check that got no answer is tried again soon, since at login the network is often not up yet,
/// and never counts as the day's check.
public struct UpdateSchedule: Equatable, Sendable {
    public static let checkInterval: TimeInterval = 24 * 60 * 60
    /// Less than the 15 minutes between the platform layers' looks, so the next look retries.
    public static let retryInterval: TimeInterval = 10 * 60

    /// When GitHub last answered. This is what the platform layer saves between runs.
    public private(set) var lastAnswer: Date?
    /// When the last check failed; nil once a later one gets an answer.
    public private(set) var lastFailure: Date?
    private var answeredThisRun = false

    public init(lastAnswer: Date?) {
        self.lastAnswer = lastAnswer
    }

    public func isDue(at now: Date) -> Bool {
        if let lastFailure { return Self.hasPassed(Self.retryInterval, since: lastFailure, now: now) }
        guard answeredThisRun, let lastAnswer else { return true }
        return Self.hasPassed(Self.checkInterval, since: lastAnswer, now: now)
    }

    public mutating func recordAnswer(at now: Date) {
        lastAnswer = now
        lastFailure = nil
        answeredThisRun = true
    }

    public mutating func recordFailure(at now: Date) {
        lastFailure = now
    }

    /// One line for the settings, so a failed check never looks like "up to date".
    public func summary(formatDate: (Date) -> String) -> String {
        let answered = lastAnswer.map(formatDate)
        if lastFailure != nil {
            return "Last update check failed" + (answered.map { "; last worked \($0)" } ?? "")
        }
        return answered.map { "Last checked for updates \($0)" } ?? "Not checked for updates yet"
    }

    /// A time in the future means the clock was set back, so it can't be measured from.
    private static func hasPassed(_ interval: TimeInterval, since start: Date, now: Date) -> Bool {
        let elapsed = now.timeIntervalSince(start)
        return elapsed < 0 || elapsed >= interval
    }
}

/// What one check came to.
public enum UpdateOutcome: Equatable, Sendable {
    case status(UpdateStatus)
    /// No usable answer. `reason` is for the user; `log` is the metadata-only form for the log.
    case failed(reason: String, log: String)
}

extension UpdateCheck {
    /// Reads GitHub's HTTP answer. Anything but a readable releases list is a failure.
    public static func outcome(httpStatus: Int, body: Data, current: AppVersion,
                               platform: UpdatePlatform) -> UpdateOutcome {
        guard httpStatus == 200 else {
            // Without signing in, GitHub allows 60 requests an hour from one address.
            let limited = httpStatus == 403 || httpStatus == 429
            return .failed(
                reason: limited
                    ? "GitHub is limiting how often it can be asked. Try again in an hour."
                    : "GitHub answered with error \(httpStatus).",
                log: "HTTP \(httpStatus)"
            )
        }
        do {
            let latest = try latestRelease(in: body, for: platform)
            return .status(status(current: current, latest: latest))
        } catch {
            return .failed(reason: "GitHub's answer couldn't be read.", log: "unreadable response")
        }
    }

    /// Whether to put up the notice for this version by itself: once per version. After that the
    /// menu row is the reminder.
    public static func shouldAnnounce(_ version: AppVersion, lastAnnounced: String?) -> Bool {
        lastAnnounced.flatMap { AppVersion($0) } != version
    }

    /// The link as a URL, but only an https one into Wend's own releases on github.com: it comes
    /// from the network, so nothing else in an answer ever gets opened.
    public static func trustedLink(_ string: String) -> URL? {
        guard let parts = URLComponents(string: string),
              parts.scheme == "https", parts.host?.lowercased() == "github.com",
              parts.user == nil, parts.password == nil, parts.port == nil
        else { return nil }
        let path = parts.path.lowercased()   // already percent-decoded
        let releases = "/nachum-shmilovitz-66/wend/releases"
        guard path == releases || path.hasPrefix(releases + "/"),
              !path.split(separator: "/").contains("..")
        else { return nil }
        return parts.url
    }
}
