import ConsoleKit
import Darwin
import Foundation

/// What macOS keeps about one launch of an app, read with its own `lsappinfo`.
struct LaunchRecord: Sendable {
    /// Such as "ASN:0x0-0xce8fe83:".
    let id: String
    let path: String?
    /// Itself, and what it started, however far down and in earlier launches too.
    let started: Set<pid_t>
    /// Apps opened from it, in earlier launches too.
    let children: [String]
    /// It has a Dock icon.
    let isRegular: Bool

    private enum Key {
        static let exited = "LSApplicationExitedButHasRemainingCoalitionPIDsOrNonForegroundChildrenApplicationsKey"
        static let children = "LSApplicationChildApplicationASNsArrayKey"
        static let childrenBefore = "LSApplicationRelatedApplicationASNsArrayKey"
        static let started = "LSApplicationCoalitionPIDsKey"
        static let startedBefore = "LSApplicationRelatedApplicationCoalitionPIDsArrayKey"
        static let read = [
            "LSASN", "LSBundlePath", "ApplicationType", children, childrenBefore, started, startedBefore,
        ]
    }

    /// Apps that have a Dock icon and were quit, with something of theirs still running.
    static func exited() -> [LaunchRecord] {
        let answer = ask(["find", "--includeExitedApplications", "\(Key.exited)=true", "ApplicationType=Foreground"])
        return ids(in: answer ?? "").compactMap(read)
    }

    static func read(_ id: String) -> LaunchRecord? {
        let answer = ask(["-all", "info"] + Key.read.flatMap { ["-only", $0] } + [id])
        // Asked about an app that's gone, it can answer about another.
        return answer.flatMap(LaunchRecord.init).flatMap { $0.id == id ? $0 : nil }
    }

    init?(_ answer: String) {
        /// The value after a key: text in quotes, a list in brackets, or a word.
        func value(_ key: String) -> String? {
            guard let start = answer.range(of: "\"\(key)\"=")?.upperBound else { return nil }
            let rest = answer[start...]
            switch rest.first {
            case "\"": return rest.dropFirst().prefix { $0 != "\"" }.description
            case "(": return rest.dropFirst().prefix { $0 != ")" }.description
            default: return rest.prefix { !$0.isWhitespace && $0 != "," }.description
            }
        }
        func pids(_ key: String) -> [pid_t] {
            (value(key) ?? "").split { $0 == "," || $0.isWhitespace }.compactMap { pid_t($0) }.filter { $0 > 1 }
        }
        guard let id = value("LSASN").flatMap({ Self.ids(in: $0).first }) else { return nil }
        self.id = id
        path = value("LSBundlePath")
        started = Set(pids(Key.started) + pids(Key.startedBefore))
        children = [Key.children, Key.childrenBefore].flatMap { Self.ids(in: value($0) ?? "") }
        isRegular = value("ApplicationType") == "Foreground"
    }

    /// Some answers have the app's name before the last colon.
    static func ids(in text: String) -> [String] {
        text.matches(of: /ASN:0x[0-9a-f]+-0x[0-9a-f]+/).map { "\($0.output):" }
    }

    /// It answers in a few milliseconds.
    private static func ask(_ arguments: [String]) -> String? {
        Command.run("/usr/bin/lsappinfo", arguments, limit: .seconds(2)).map { String(decoding: $0, as: UTF8.self) }
    }
}
