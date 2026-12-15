import Foundation
import SQLite3
import Darwin

struct TurnKey: Hashable {
    let thread: UUID
    let turn: UUID
    init?(_ conversation: String, _ id: String) {
        guard let a = UUID(uuidString: conversation), let b = UUID(uuidString: id) else { return nil }
        thread = a
        turn = b
    }
}

struct FinishEvent {
    let key: TurnKey
    let date: Date
    enum Kind { case local, desktop, interrupt }
    let kind: Kind
}

/// Local completion is authoritative only when there is an actual final answer.
/// An SSH turn needs a desktop completion notice AND a user chat in the Mac's index.
extension SessionStore {
    func completedReplies(after cutoff: Date) -> [FinishEvent] {
        guard (try? prepare()) != nil, let db else { return [] }
        let sql = """
        WITH recent AS MATERIALIZED (
            SELECT s.id, \(historyKey) AS history_id, archived, attached_thread_parent_id, agent_role, source, thread_source
            FROM main.threads AS s WHERE updated_at >= ?1
        )
        SELECT s.id, t.turn_id, t.completed_at
        FROM recent s
        JOIN history.thread_turns t ON s.history_id=t.thread_id
        WHERE t.completed_at > ?1
          AND t.status='completed' AND t.error_json IS NULL AND t.final_agent_item_id IS NOT NULL
          AND s.archived=0 AND s.attached_thread_parent_id IS NULL AND s.agent_role IS NULL
          AND s.source IN ('vscode','cli','exec','desktop','appServer','{"custom":"chatgpt"}','{"custom":"atlas"}')
          AND s.thread_source IN ('user','realtime_voice')
        ORDER BY t.completed_at DESC LIMIT 48
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db,sql,-1,&statement,nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int64(statement,1,Int64(cutoff.timeIntervalSince1970))
        var result = [FinishEvent]()
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let a = sqlite3_column_text(statement,0), let b = sqlite3_column_text(statement,1),
                  let key = TurnKey(String(cString:a),String(cString:b)) else { continue }
            let date = Date(timeIntervalSince1970:sqlite3_column_double(statement,2))
            result.append(FinishEvent(key:key,date:date,kind:.local))
        }
        return result
    }

    func confirmedSSHChat(_ id: UUID) -> Bool {
        let url = home.appendingPathComponent("sqlite/codex.db")
        var handle: OpaquePointer?
        var cursor: OpaquePointer?
        defer { sqlite3_finalize(cursor); if let handle { sqlite3_close_v2(handle) } }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        let sql = """
        SELECT 1 FROM local_thread_catalog c JOIN local_thread_catalog_hosts h ON h.host_id=c.host_id
        WHERE c.thread_id=?1 AND h.host_kind='ssh' AND c.missing_candidate=0
          AND c.source_kind IN ('vscode','cli','exec','desktop','appServer')
          AND c.thread_source IN ('user','realtime_voice')
          AND NOT EXISTS (SELECT 1 FROM local_thread_catalog other
                         WHERE other.thread_id=c.thread_id AND other.host_id<>c.host_id)
        """
        guard sqlite3_open_v2(url.absoluteString + "?mode=ro",&handle,flags,nil) == SQLITE_OK,
              sqlite3_db_readonly(handle,"main") == 1,
              sqlite3_exec(handle,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil) == SQLITE_OK,
              sqlite3_prepare_v2(handle,sql,-1,&cursor,nil) == SQLITE_OK else { return false }
        sqlite3_busy_timeout(handle,80)
        sqlite3_bind_text(cursor,1,id.uuidString.lowercased(),-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        return sqlite3_step(cursor) == SQLITE_ROW
    }
}

/// Read deltas from the main desktop process and its sibling host manager.
/// Nothing is sent or persisted. Ignore all lines except the two exact metadata records.
final class DesktopNotices {
    private let root: URL
    private let utc: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT:0)
        f.dateFormat = "yyyy/MM/dd"
        return f
    }()
    private let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let completed = " info [electron-message-handler] [desktop-notifications] received turn-complete "
    private let stopped = " info [host-app-server-manager] Sending turn interrupt "
    private var positions = [ino_t: Int64]()
    private var files = [URL]()
    private var nextScan = Date.distantPast
    private var initial = true
    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/com.openai.codex")) {
        self.root = root
    }
    func reset() {
        positions.removeAll()
        files.removeAll()
        initial = true
        nextScan = .distantPast
    }

    func parse(_ line: String) -> FinishEvent? {
        guard line.utf8.count < 2048, line.utf8.count > 95 else { return nil }
        let rest = line.dropFirst(24)
        let interrupt = rest.hasPrefix(stopped)
        guard interrupt || rest.hasPrefix(completed),
              let date = iso.date(from:String(line.prefix(24))) else { return nil }
        let fields = rest.dropFirst(interrupt ? stopped.count : completed.count).split(separator:" ")
        func unique(_ prefix: String) -> String? {
            let matches = fields.filter { $0.hasPrefix(prefix) }
            return matches.count == 1 ? String(matches[0].dropFirst(prefix.count)) : nil
        }
        guard let thread = unique(interrupt ? "threadId=" : "conversationId="),
              let turn = unique("turnId="), let key = TurnKey(thread,turn) else { return nil }
        let failed = ["failed","interrupted","canceled","cancelled","error"].contains(unique("status=") ?? "")
        return FinishEvent(key:key,date:date,kind:interrupt || failed ? .interrupt : .desktop)
    }

    private func discover(now: Date, pid: pid_t, launch: Date?) {
        // Date directories follow UTC. A process may keep writing the launch-day file.
        let days = Set([now, now.addingTimeInterval(-86400), launch ?? now].map { utc.string(from:$0) })
        let prefix = "codex-desktop-"
        var groups = [String:[URL]]()
        var active = Set<String>()
        for day in days {
            let directory = root.appendingPathComponent(day)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath:directory.path) else { continue }
            for name in names where name.hasPrefix(prefix) && name.hasSuffix(".log") {
                let group = String(name.dropFirst(prefix.count).prefix(36))
                let suffix = name.dropFirst(prefix.count+36)
                guard UUID(uuidString:group) != nil, suffix.hasPrefix("-"), suffix.contains("-t0-") else { continue }
                if suffix.hasPrefix("-\(pid)-t0-") { active.insert(group) }
                groups[group,default:[]].append(directory.appendingPathComponent(name))
            }
        }
        files = active.flatMap { groups[$0] ?? [] }
        nextScan = now.addingTimeInterval(files.isEmpty ? 2 : 5)
    }

    func poll(now: Date, pid: pid_t, launch: Date?) -> [FinishEvent] {
        if now >= nextScan { discover(now:now,pid:pid,launch:launch) }
        var events = [FinishEvent]()
        var alive = Set<ino_t>()
        for url in files {
            var info = stat()
            guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
            alive.insert(info.st_ino)
            let size = info.st_size
            if initial { positions[info.st_ino] = size; continue }
            let offset = positions[info.st_ino] ?? 0
            if offset == size { continue }
            var from = offset > size ? 0 : offset
            let clipped = size - from > 262144
            if clipped { from = size - 262144 }
            let fd = open(url.path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
            guard fd >= 0 else { continue }
            let reader = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer { try? reader.close() }
            var real = stat()
            guard fstat(fd,&real) == 0, real.st_ino == info.st_ino, real.st_mode & S_IFMT == S_IFREG,
                  (try? reader.seek(toOffset:UInt64(from))) != nil,
                  let data = try? reader.read(upToCount:Int(size-from)) else { continue }
            guard let last = data.lastIndex(of:10) else {
                if clipped { positions[info.st_ino] = size }
                continue
            }
            positions[info.st_ino] = from + Int64(last+1)
            if data.range(of:Data(completed.utf8)) == nil && data.range(of:Data(stopped.utf8)) == nil { continue }
            let start = clipped ? (data.firstIndex(of:10) ?? last)+1 : 0
            guard start < last else { continue }
            for line in data[start..<last].split(separator:10) where line.count < 2048 {
                if let event = parse(String(decoding:line,as:UTF8.self)) { events.append(event) }
            }
        }
        positions = positions.filter { alive.contains($0.key) }
        initial = false
        return events
    }
}

/// Serialized on the session queue. A missing activity row, timeout, reconnect
/// or disappearance of a running indicator can never generate a celebration.
final class CompletionMonitor {
    private let notices: DesktopNotices
    private var process: pid_t?
    private var baseline = Date.distantFuture
    private var lastPoll = Date.distantPast
    private var seen = [TurnKey:Date]()
    private var candidates = [TurnKey:Date]()
    private var lastFire = Date.distantPast
    static let coalescing: TimeInterval = 20
    init(notices: DesktopNotices = DesktopNotices()) { self.notices = notices }
    func reset() {
        process = nil
        baseline = .distantFuture
        candidates.removeAll()
        notices.reset()
    }
    func poll(store: SessionStore, now: Date, pid: pid_t, launch: Date?) -> Bool {
        let gap = now.timeIntervalSince(lastPoll)
        lastPoll = now
        if gap < 0 { lastFire = .distantPast }
        if pid != process || gap < 0 || gap > 15 {
            reset()
            process = pid
            baseline = now
            _ = notices.poll(now:now,pid:pid,launch:launch)
            return false
        }
        let since = max(baseline,now.addingTimeInterval(-15))
        var events = notices.poll(now:now,pid:pid,launch:launch)
        events.append(contentsOf:store.completedReplies(after:since))
        return accept(events,now:now,after:since,isSSH:store.confirmedSSHChat)
    }

    func accept(_ events: [FinishEvent], now: Date, after cutoff: Date, isSSH: (UUID)->Bool) -> Bool {
        seen = seen.filter { now.timeIntervalSince($0.value) < 600 }
        candidates = candidates.filter { $0.value > cutoff }
        var ready = false
        // Interrupts can come from another file, in either read order.
        for e in events where e.kind == .interrupt && e.date <= now.addingTimeInterval(1) {
            seen[e.key] = now
            candidates[e.key] = nil
        }
        for e in events where e.kind != .interrupt && e.date > cutoff && e.date <= now.addingTimeInterval(1) {
            guard seen[e.key] == nil else { continue }
            if e.kind == .local {
                candidates[e.key] = nil
                seen[e.key] = now
                ready = ready || e.date >= lastFire.addingTimeInterval(Self.coalescing)
            } else if candidates[e.key] == nil {
                candidates[e.key] = e.date
            }
        }
        for (key,date) in candidates where now.timeIntervalSince(date) >= 0.65 {
            if isSSH(key.thread) {
                seen[key] = now
                candidates[key] = nil
                ready = ready || date >= lastFire.addingTimeInterval(Self.coalescing)
            }
        }
        if ready { lastFire = now }
        return ready
    }
}
