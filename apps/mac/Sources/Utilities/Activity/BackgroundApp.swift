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

    /// Asks everything it left to end, never forcing it. The reading is seconds old, so it does nothing if the app has
    /// been opened again, and asks only processes that are still the same ones.
    func quit() {
        guard LaunchRecord.exited().contains(where: { $0.id == id }) else { return }
        for leftover in leftovers where Processes.info(of: leftover.pid)?.started == leftover.started {
            kill(leftover.pid, SIGTERM)
        }
    }

    // MARK: Reading

    /// The apps the Dock says are running in the background, most memory first.
    static func sample() -> [BackgroundApp] {
        guard #available(macOS 27, *) else { return [] }
        let exited = LaunchRecord.exited()
        guard !exited.isEmpty else { return [] }
        let open = openApps()
        return exited.compactMap { record in
            guard let path = record.path else { return nil }
            let helpers = record.children.compactMap(LaunchRecord.read).filter { isHelper($0, of: path) }
            let started = helpers.reduce(record.started) { $0.union($1.started) }
            let leftovers = started.compactMap { leftover($0, of: path, open: open) }
            return leftovers.isEmpty ? nil : BackgroundApp(id: record.id, path: path, leftovers: leftovers)
        }
        .sorted { ($0.bytes, $0.id) > ($1.bytes, $1.id) }
    }

    /// Where every app with a Dock or menu bar icon runs from, without the helpers inside one. Asked as for the leftovers,
    /// since macOS can spell an app's own path another way.
    private static func openApps() -> Set<String> {
        Set(
            NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }.compactMap { app in
                guard let file = Processes.executable(of: app.processIdentifier),
                    let path = AppMemory.appPath(of: app.processIdentifier)
                else { return nil }
                return file.dropFirst(path.count).contains(".app/") ? nil : path
            })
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
        if path(pid).map(Processes.isPartOfMacOS) == true { return true }
        var next: pid_t? = pid
        while let pid = next, pid > 1 {
            if let path = path(pid), open.contains(where: { path.hasPrefix($0 + "/") }) { return true }
            next = parent(pid)
        }
        return false
    }

    /// Nil for what isn't its to end. When it started is read first, so a number reused halfway never passes for this one.
    private static func leftover(_ pid: pid_t, of app: String, open: Set<String>) -> Leftover? {
        guard let started = Processes.info(of: pid)?.started, !belongsToAnother(pid, open: open),
            let path = Processes.executable(of: pid), let bytes = AppMemory.footprint(of: pid)
        else { return nil }
        // What it was started as says more than a file named after its version, but macOS cuts it short.
        let file = URL(fileURLWithPath: path).lastPathComponent
        let name = Processes.name(of: pid).flatMap { file.hasPrefix($0) ? nil : $0 } ?? file
        return Leftover(pid: pid, started: started, name: name, bytes: bytes, isItsOwn: path.hasPrefix(app + "/"))
    }
}
