import Foundation
import SQLite3
import Darwin

struct TurnKey: Hashable {
    let thread: UUID
    let turn: UUID
    init(thread:UUID,turn:UUID) {self.thread=thread;self.turn=turn}
    init?(_ conversation: String, _ id: String) {
        guard let a = UUID(uuidString: conversation), let b = UUID(uuidString: id) else { return nil }
        thread = a
        turn = b
    }
}

struct FinishEvent {
    let key: TurnKey
    let date: Date
    // A follow-up is a candidate only. It is never a terminal badge event.
    enum Kind { case local, desktop, followUp, interrupt }
    let kind: Kind
}

/// Local completion is authoritative only when there is an actual final answer.
/// An SSH turn needs a unique user chat in the Mac's index. When desktop
/// notifications are off, also require the matching recent host snapshot.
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
        matchesSSHChat(id,window:nil)
    }

    func confirmedSSHReply(_ id: UUID, progress: Date, signal: Date) -> Bool {
        matchesSSHChat(id,window:(progress,signal))
    }

    private func matchesSSHChat(_ id: UUID, window: (progress: Date, signal: Date)?) -> Bool {
        let url = home.appendingPathComponent("sqlite/codex.db")
        var handle: OpaquePointer?
        var cursor: OpaquePointer?
        defer { sqlite3_finalize(cursor); if let handle { sqlite3_close_v2(handle) } }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        // SSH timestamps are in whole seconds. Cross-check that an inactive
        // snapshot superseded the last progress, is close to the follow-up
        // and does not belong to a newer input. Missing schema fails closed.
        let checkSnapshot = """
          AND typeof(c.source_updated_at) IN ('integer','real')
          AND typeof(c.source_recency_at) IN ('integer','real')
          AND c.source_updated_at > ?2 AND c.source_updated_at BETWEEN ?3 AND ?4
          AND c.source_recency_at > 0 AND c.source_recency_at <= ?2 + 1
          AND c.source_recency_at <= c.source_updated_at
          AND NOT EXISTS (SELECT 1 FROM active_chat_turns a WHERE a.thread_id=c.thread_id)
        """
        let sql = """
        SELECT 1 FROM local_thread_catalog c JOIN local_thread_catalog_hosts h ON h.host_id=c.host_id
        WHERE c.thread_id=?1 AND h.host_kind='ssh' AND c.missing_candidate=0
          AND c.source_kind IN ('vscode','cli','exec','desktop','appServer')
          AND c.thread_source IN ('user','realtime_voice')
          AND NOT EXISTS (SELECT 1 FROM local_thread_catalog other
                         WHERE other.thread_id=c.thread_id AND other.host_id<>c.host_id)
        \(window == nil ? "" : checkSnapshot)
        """
        guard sqlite3_open_v2(url.absoluteString + "?mode=ro",&handle,flags,nil) == SQLITE_OK,
              sqlite3_db_readonly(handle,"main") == 1,
              sqlite3_exec(handle,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil) == SQLITE_OK,
              sqlite3_prepare_v2(handle,sql,-1,&cursor,nil) == SQLITE_OK else { return false }
        sqlite3_busy_timeout(handle,80)
        sqlite3_bind_text(cursor,1,id.uuidString.lowercased(),-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        if let window {
            sqlite3_bind_double(cursor,2,window.progress.timeIntervalSince1970)
            sqlite3_bind_double(cursor,3,window.signal.timeIntervalSince1970-30)
            sqlite3_bind_double(cursor,4,window.signal.timeIntervalSince1970+1)
        }
        return sqlite3_step(cursor) == SQLITE_ROW
    }
}

/// Read bounded deltas from the main desktop process and its sibling host
/// manager. Each consumer has an independent cursor. No log text is retained.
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
    private let response = " info [AppServerConnection] response_routed "
    private let progress = " info [host-app-server-manager] Reasoning summary item completed "
    private let followUp = " info [cumberbatch] cumberbatch_safety_decision "
    func isTerminal(_ body:Data)->Bool {
        body.starts(with:completed.utf8) || body.starts(with:stopped.utf8)
    }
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

    /// The two readers share the same strict start/progress parser, never
    /// their cursors. A start has no turn ID and invalidates older progress.
    struct Activity {
        let thread: UUID
        let turn: UUID?
        let date: Date
    }
    func activity(_ data: Data) -> Activity? {
        let body = data.dropFirst(24)
        let start = body.starts(with:response.utf8)
        guard start || body.starts(with:progress.utf8) else { return nil }
        let fields = body.dropFirst(start ? response.utf8.count : progress.utf8.count).split(separator:32)
        func field(_ key:String) -> String? {
            let matches = fields.filter { $0.starts(with:key.utf8) }
            guard matches.count == 1 else { return nil }
            return String(decoding:matches[0].dropFirst(key.utf8.count),as:UTF8.self)
        }
        if start {
            guard field("method=") == "turn/start", field("errorCode=") == "null",
                  field("hadPending=") == "true" else { return nil }
        }
        guard let raw = field(start ? "conversationId=" : "threadId="),
              let thread = UUID(uuidString:raw),
              let date = iso.date(from:String(decoding:data.prefix(24),as:UTF8.self)) else { return nil }
        if start { return Activity(thread:thread,turn:nil,date:date) }
        guard let rawTurn = field("turnId="), let turn = UUID(uuidString:rawTurn) else { return nil }
        return Activity(thread:thread,turn:turn,date:date)
    }

    /// The desktop can prepare a suggested follow-up after a turn even if
    /// turn notifications are disabled. It can also catch up on old turns
    /// and run after an interruption. Never treat this alone as success.
    private func followUpCandidate(_ data: Data) -> FinishEvent? {
        let body = data.dropFirst(24)
        guard body.starts(with:followUp.utf8) else { return nil }
        let fields = body.dropFirst(followUp.utf8.count).split(separator:32)
        func identifier(_ prefix:String) -> UUID? {
            let matches = fields.filter { $0.starts(with:prefix.utf8) }
            guard matches.count == 1 else { return nil }
            return UUID(uuidString:String(decoding:matches[0].dropFirst(prefix.utf8.count),as:UTF8.self))
        }
        // Only recognize the observed metadata shape. The suggestion's own
        // display setting is unrelated to the success of the user's turn.
        guard fields.count == 3,
              fields.contains(where: { $0.elementsEqual("suppressed=false".utf8) || $0.elementsEqual("suppressed=true".utf8) }),
              let thread = identifier("sourceThreadId="), let turn = identifier("sourceTurnId="),
              let date = iso.date(from:String(decoding:data.prefix(24),as:UTF8.self)) else { return nil }
        return FinishEvent(key:TurnKey(thread:thread,turn:turn),date:date,kind:.followUp)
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

    func scan(now:Date,pid:pid_t,launch:Date?,prime:Bool,consume:(Data)->Void) {
        if now >= nextScan { discover(now:now,pid:pid,launch:launch) }
        var alive = Set<ino_t>()
        for url in files {
            var info = stat()
            guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == S_IFREG,info.st_uid==getuid() else { continue }
            alive.insert(info.st_ino)
            let size = info.st_size
            if initial && !prime { positions[info.st_ino] = size; continue }
            let limit:Int64 = prime && positions[info.st_ino] == nil ? 2*1024*1024:262144
            let offset = positions[info.st_ino] ?? 0
            if offset == size { continue }
            var from = offset > size ? 0 : offset
            let clipped = size - from > limit
            if clipped { from = size - limit }
            let fd = open(url.path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
            guard fd >= 0 else { continue }
            let reader = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer { try? reader.close() }
            var real = stat()
            guard fstat(fd,&real) == 0, real.st_ino == info.st_ino, real.st_dev==info.st_dev,
                  real.st_uid==getuid(),real.st_mode & S_IFMT == S_IFREG,
                  (try? reader.seek(toOffset:UInt64(from))) != nil,
                  let data = try? reader.read(upToCount:Int(size-from)) else { continue }
            guard let last = data.lastIndex(of:10) else {
                if clipped { positions[info.st_ino] = size }
                continue
            }
            positions[info.st_ino] = from + Int64(last+1)
            let start = clipped ? (data.firstIndex(of:10) ?? last)+1 : 0
            guard start < last else { continue }
            consume(data[start..<last])
        }
        positions = positions.filter { alive.contains($0.key) }
        initial = false
    }

    func poll(now: Date, pid: pid_t, launch: Date?, observe: ((Activity)->Void)? = nil) -> [FinishEvent] {
        var events = [FinishEvent]()
        scan(now:now,pid:pid,launch:launch,prime:false) { data in
            for line in data.split(separator:10) where (96..<2048).contains(line.count) {
                if isTerminal(line.dropFirst(24)) {
                    if let event = parse(String(decoding:line,as:UTF8.self)) { events.append(event) }
                } else if let observe {
                    if let mark = activity(line) { observe(mark) }
                    else if let signal = followUpCandidate(line) { events.append(signal) }
                }
            }
        }
        return events
    }
}

/// Serialized on the session queue. A missing activity row, timeout, reconnect
/// or disappearance of a running indicator can never generate a celebration.
final class CompletionMonitor {
    private let notices: DesktopNotices
    private var process: pid_t?
    private var launched: Date?
    private var baseline = Date.distantFuture
    private var lastPoll = Date.distantPast
    private var seen = [TurnKey:Date]()
    private var candidates = [TurnKey:FinishEvent]()
    private var latest = [UUID:DesktopNotices.Activity]()
    private static let progressWindow: TimeInterval = 120
    private var lastFire = Date.distantPast
    static let coalescing: TimeInterval = 20
    init(notices: DesktopNotices = DesktopNotices()) { self.notices = notices }
    func reset() {
        process = nil
        launched = nil
        baseline = .distantFuture
        candidates.removeAll()
        latest.removeAll()
        notices.reset()
    }
    func poll(store: SessionStore, now: Date, pid: pid_t, launch: Date?) -> Bool {
        let gap = now.timeIntervalSince(lastPoll)
        lastPoll = now
        if gap < 0 { lastFire = .distantPast }
        if pid != process || launched != launch || gap < 0 || gap > 15 {
            reset()
            process = pid
            launched = launch
            baseline = now
            _ = notices.poll(now:now,pid:pid,launch:launch)
            return false
        }
        let since = max(baseline,now.addingTimeInterval(-15))
        let oldest = max(baseline,now.addingTimeInterval(-Self.progressWindow))
        latest = latest.filter { $0.value.date > oldest }
        var events = notices.poll(now:now,pid:pid,launch:launch) { [self] mark in
            guard mark.date > oldest, mark.date <= now.addingTimeInterval(1),
                  mark.date > (latest[mark.thread]?.date ?? .distantPast) else { return }
            latest[mark.thread] = mark
        }
        events.append(contentsOf:store.completedReplies(after:since))
        return accept(events,now:now,after:since,isSSH:store.confirmedSSHChat,
                      corroborate:store.confirmedSSHReply)
    }

    func accept(_ events: [FinishEvent], now: Date, after cutoff: Date, isSSH: (UUID)->Bool,
                corroborate: (UUID,Date,Date)->Bool = { _,_,_ in false }) -> Bool {
        seen = seen.filter { now.timeIntervalSince($0.value) < 600 }
        candidates = candidates.filter { $0.value.date > cutoff }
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
            } else if candidates[e.key] == nil || (e.kind == .desktop && candidates[e.key]?.kind == .followUp) {
                // An explicit notification always takes precedence, regardless of file order.
                candidates[e.key] = e
            }
        }
        for (key,event) in candidates where now.timeIntervalSince(event.date) >= 0.65 {
            if event.kind == .followUp {
                guard let mark = latest[key.thread], mark.turn == key.turn, mark.date < event.date,
                      corroborate(key.thread,mark.date,event.date) else { continue }
            } else {
                guard isSSH(key.thread) else { continue }
            }
            seen[key] = now
            candidates[key] = nil
            ready = ready || event.date >= lastFire.addingTimeInterval(Self.coalescing)
        }
        if ready { lastFire = now }
        return ready
    }
}
