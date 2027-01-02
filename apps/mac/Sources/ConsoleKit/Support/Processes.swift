import Darwin

/// Everything running on the Mac, and where each runs from.
public enum Processes {
    public static func all() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let found = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(found, 0)).filter { $0 > 0 }
    }

    public static func executable(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// What it was started as, up to 32 characters.
    public static func name(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static func info(of pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    public static func isPartOfMacOS(_ path: String) -> Bool {
        ["/System/", "/Library/Apple/", "/usr/libexec/", "/usr/sbin/"].contains(where: path.hasPrefix)
    }
}

extension proc_bsdinfo {
    /// When it started, in microseconds. A number is reused once its process ends, so both say which one it is.
    public var started: UInt64 { pbi_start_tvsec * 1_000_000 + pbi_start_tvusec }
}
