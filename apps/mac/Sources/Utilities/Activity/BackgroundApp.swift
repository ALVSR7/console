import AppKit
import ConsoleKit
import Darwin

/// An app that was quit but left something running, such as a helper or a tool it started. From macOS 27 on, it stays in
/// the Dock as "Running in Background" until all of that has ended.
struct BackgroundApp: Identifiable, Sendable {
    struct Leftover: Sendable {
        let pid: pid_t
        /// A number is reused once its process ends, so both say which one it is.
        let started: UInt64
        let name: String
        let bytes: UInt64
        /// Part of the app itself, rather than something it started, such as a coding agent.
        let isItsOwn: Bool
    }

    /// What macOS calls this launch of the app.
    let id: String
    let path: String
    let leftovers: [Leftover]

    var bytes: UInt64 { leftovers.reduce(0) { $0 + $1.bytes } }
    /// Ending someone's tools can lose their work.
    var hasTools: Bool { leftovers.contains { !$0.isItsOwn } }
    /// Each once, such as "bun, claude, Python".
    var names: String {
        Set(leftovers.map(\.name)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .joined(separator: ", ")
    }

    /// Asks everything it left to end, never forcing it. The reading is seconds old, so only processes that are still the
    /// same ones are asked.
    func quit() {
        for leftover in leftovers where Processes.started(leftover.pid) == leftover.started {
            kill(leftover.pid, SIGTERM)
        }
    }

    // MARK: Reading

    /// The apps the Dock says are running in the background, most memory first.
    static func sample() -> [BackgroundApp] {
        guard #available(macOS 27, *) else { return [] }
        let exited = LaunchRecord.exited()
        guard !exited.isEmpty else { return [] }
        // By where they run from, as for the leftovers, since macOS can spell an app's own path another way.
        let open = Set(
            NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                .compactMap { AppMemory.appPath(of: $0.processIdentifier) })
        return exited.compactMap { record in
            guard let path = record.path else { return nil }
            let helpers = record.children.compactMap(LaunchRecord.read).filter { isHelper($0, of: path) }
            let started = helpers.reduce(record.started) { $0.union($1.started) }
            let leftovers = started.filter { !belongsToAnother($0, open: open) }.compactMap { leftover($0, of: path) }
            return leftovers.isEmpty ? nil : BackgroundApp(id: record.id, path: path, leftovers: leftovers)
        }
        .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
    }

    /// macOS calls every app opened from another its child, such as one opened from Terminal. Those stay; only one inside
    /// the app is a helper.
    static func isHelper(_ child: LaunchRecord, of path: String) -> Bool {
        !child.isRegular && child.path?.hasPrefix(path + "/") == true
    }

    /// Whether a process is part of macOS, or of an app that's `open`: inside it, or started by it, however far up.
    static func belongsToAnother(
        _ pid: pid_t, open: Set<String>, path: (pid_t) -> String? = Processes.executable,
        parent: (pid_t) -> pid_t? = { Processes.info(of: $0).map { pid_t($0.pbi_ppid) } }
    ) -> Bool {
        if path(pid)?.hasPrefix("/System/") == true { return true }
        var next: pid_t? = pid
        while let pid = next, pid > 1 {
            if let path = path(pid), open.contains(where: { path.hasPrefix($0 + "/") }) { return true }
            next = parent(pid)
        }
        return false
    }

    private static func leftover(_ pid: pid_t, of app: String) -> Leftover? {
        guard let bytes = AppMemory.footprint(of: pid), let path = Processes.executable(of: pid),
            let started = Processes.started(pid)
        else { return nil }
        // What it was started as says more than a file named after its version, but macOS cuts it short.
        let file = URL(fileURLWithPath: path).lastPathComponent
        let name = Processes.name(of: pid).flatMap { file.hasPrefix($0) ? nil : $0 } ?? file
        return Leftover(pid: pid, started: started, name: name, bytes: bytes, isItsOwn: path.hasPrefix(app + "/"))
    }
}
