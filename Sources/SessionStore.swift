import Foundation
import SQLite3

/// A successful turn/start or a live turn-progress event on this desktop.
/// These hints have a thread ID but no host ID. Only the catalog can give
/// them SSH provenance. Neither a catalog timestamp nor a timeout is a reply.
struct SSHRun {
    let started:Date
    let observed:Date
    let turn:UUID?
    static let freshness:TimeInterval = 5*60

    func visible(at now:Date,launch:Date?,updated:Date)->Bool {
        guard let launch,started>=launch.addingTimeInterval(-1),started<=observed,
              (-2...Self.freshness).contains(now.timeIntervalSince(observed)) else {return false}
        // A newer host snapshot can supersede the last observed progress
        // even without a completion notification. Recency may still refer
        // to an older input if the start was outside the retained log tail.
        return !(updated>observed && updated<=now.addingTimeInterval(2))
    }
}

/// A serial, read-only session index. The separate request reader runs after
/// the query and only for active turns with a validated event stream.
final class SessionStore {
    enum Failure: Error { case missing, incompatible, busy }
    let home: URL
    private(set) var db: OpaquePointer?
    private var scan: OpaquePointer?
    private var listScan: OpaquePointer?
    private var actionScan: OpaquePointer?
    private var pendingScan:OpaquePointer?
    private var locationScan:OpaquePointer?
    private let waiting:WaitingStream
    private var identity: [UInt64] = []
    private(set) var readStateAvailable = false
    private static let desktop = "Codex Desktop"
    // A resumed thread may have a file named rollout-…-<thread>_<segment>.jsonl.
    // Codex keeps the stable thread ID for navigation but keys the new turns
    // by segment. Require the exact owner, a distinct non-thread ID, and a
    // newer latest turn. A follow-up can advance recency without starting a
    // new turn. With different times, require either a closed interval around
    // recency or fresh desktop activity for this exact local conversation.
    // ?3 is optional; completion queries leave it NULL. Never count it directly.
    private static let segmentKey = """
    CASE WHEN length(s.id)=36 AND s.recency_at_ms>0
              AND substr(s.rollout_path,-80,38)='-' || s.id || '_'
              AND s.rollout_path GLOB '*/rollout-*-????????-????-????-????-????????????_????????-????-????-????-????????????.jsonl'
              AND length(replace(substr(s.rollout_path,-42,36),'-',''))=32
              AND substr(s.rollout_path,-42,36) NOT GLOB '*[^a-fA-F0-9-]*'
              AND NOT EXISTS (SELECT 1 FROM main.threads other WHERE other.id=substr(s.rollout_path,-42,36))
              AND (SELECT n.started_at > coalesce(
                       (SELECT o.started_at FROM history.thread_turns o
                        WHERE o.thread_id=s.id ORDER BY o.rollout_ordinal DESC LIMIT 1),0)
                     AND CASE
                       WHEN n.started_at=CAST(s.recency_at_ms/1000 AS INTEGER) THEN 1
                       WHEN n.started_at>CAST(s.recency_at_ms/1000 AS INTEGER) THEN 0
                       WHEN n.status IN ('completed','interrupted','failed')
                         THEN n.completed_at>=CAST(s.recency_at_ms/1000 AS INTEGER)
                       WHEN n.status='inProgress' AND n.completed_at IS NULL
                         THEN EXISTS (SELECT 1 FROM json_each(?3) a
                                      WHERE a.key=s.id AND a.value>=n.started_at-5)
                       ELSE 0 END
                   FROM history.thread_turns n
                   WHERE n.thread_id=substr(s.rollout_path,-42,36)
                   ORDER BY n.rollout_ordinal DESC LIMIT 1)
             THEN substr(s.rollout_path,-42,36) ELSE s.id END
    """
    private(set) var historyKey = "s.id"
    private var latestTurn:String { """
    FROM main.threads AS s
    JOIN history.thread_turns AS t ON t.rowid = (
      SELECT n.rowid FROM history.thread_turns AS n
      WHERE n.thread_id = \(historyKey) ORDER BY n.rollout_ordinal DESC LIMIT 1
    )
    WHERE s.archived = 0
      AND s.source IN ('vscode', 'cli', 'exec', 'desktop', 'appServer', '{"custom":"chatgpt"}', '{"custom":"atlas"}')
      AND s.attached_thread_parent_id IS NULL AND s.agent_role IS NULL
    """ }
    private static let live = """
    (s.updated_at >= ?1 AND t.status = 'inProgress' AND t.completed_at IS NULL)
    """
    // One SELECT determines both the icon and the count. Select the latest turn
    // before testing its status so a resumed conversation cannot appear twice.
    private func query(expanded: Bool, hasRecency: Bool) -> String {
        let ended = "t.status IN ('completed','interrupted','failed')"
        let included = expanded ? ended : "(?2 IS NOT NULL AND \(ended) AND s.id IN (SELECT value FROM json_each(?2)))"
        let status = "(\(Self.live) OR \(included))"
        // Codex's recency field is stable through file edits and tool calls.
        let time = hasRecency ? "nullif(s.recency_at_ms,0)/1000.0," : ""
        let recency = "coalesce(\(time)nullif(t.started_at,0),nullif(t.completed_at,0),s.updated_at)"
        let order = expanded ? "recency DESC, s.id DESC" : "coalesce(nullif(t.started_at,0),s.updated_at), s.id"
        return """
        SELECT s.id, substr(s.name,1,96), s.cwd, s.updated_at, t.started_at, s.originator,
               t.turn_id, t.status, coalesce(nullif(t.completed_at,0),s.updated_at), \(recency) AS recency, t.thread_id
        \(latestTurn)
          AND \(status)
        ORDER BY \(order)
        """
    }
    // Keep the activity line scoped to the current turn. Only query enum values
    // from public tool records. The result contains no command or message text.
    private static let actionQuery = """
    SELECT item_type, completed_at_ms,
      CASE WHEN item_type IN ('commandExecution','fileChange','webSearch','mcpToolCall','dynamicToolCall','imageGeneration')
             AND length(CAST(item_json AS BLOB)) < 1048576
           THEN json_extract(item_json,'$.status') END,
      CASE WHEN item_type='commandExecution' AND length(CAST(item_json AS BLOB)) < 1048576
           THEN CASE WHEN json_array_length(item_json,'$.commandActions')=1
                     THEN json_extract(item_json,'$.commandActions[0].type') END
           WHEN item_type='webSearch' AND length(CAST(item_json AS BLOB)) < 1048576
           THEN json_extract(item_json,'$.action.type') END
    FROM history.thread_items WHERE thread_id=?1 AND turn_id=?2
      AND item_type NOT IN ('reasoning','rawResponseItem')
    ORDER BY rollout_ordinal DESC LIMIT 1
    """
    private func latestAction(thread:String,turn:String,now:Date) -> SessionAction {
        guard let query = actionScan else { return .working }
        defer { sqlite3_reset(query) }
        let transient = unsafeBitCast(-1, to:sqlite3_destructor_type.self)
        guard sqlite3_bind_text(query,1,thread,-1,transient) == SQLITE_OK,
              sqlite3_bind_text(query,2,turn,-1,transient) == SQLITE_OK,
              sqlite3_step(query) == SQLITE_ROW else { return .working }
        func value(_ i:Int32) -> String {
            guard let data = sqlite3_column_text(query,i) else { return "" }
            return String(cString:data)
        }
        let age = sqlite3_column_type(query,1) == SQLITE_NULL ? nil :
            now.timeIntervalSince1970 - sqlite3_column_double(query,1)/1000
        return SessionAction.labelFor(kind:value(0),status:value(2),detail:value(3),completionAge:age)
    }
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.home = home
        waiting = WaitingStream(home:home)
    }
    deinit { close() }
    func close() {
        sqlite3_finalize(pendingScan)
        sqlite3_finalize(locationScan)
        pendingScan=nil
        locationScan=nil
        waiting.retain([])
        if let stmt = actionScan { sqlite3_finalize(stmt) }
        actionScan = nil
        if let stmt = listScan { sqlite3_finalize(stmt) }
        listScan = nil
        if let stmt = scan { sqlite3_finalize(stmt) }
        scan = nil
        if let connection = db { sqlite3_close_v2(connection) }
        db = nil
        identity.removeAll()
    }

    func prepare() throws {
        let paths = ["state_5.sqlite", "thread_history_1.sqlite"].map { home.appendingPathComponent($0) }
        let ids: [UInt64] = try paths.map {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: $0.path),
                  let inode = attrs[.systemFileNumber] as? NSNumber else { throw Failure.missing }
            return inode.uint64Value
        }
        if scan != nil, ids == identity { return }
        close()
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(paths[0].absoluteString + "?mode=ro", &db, flags, nil) == SQLITE_OK,
              sqlite3_db_readonly(db, "main") == 1 else { throw Failure.missing }
        sqlite3_busy_timeout(db, 180)
        guard sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;", nil, nil, nil) == SQLITE_OK
        else { throw Failure.incompatible }
        var attach: OpaquePointer?
        defer { sqlite3_finalize(attach) }
        guard sqlite3_prepare_v2(db, "ATTACH DATABASE ?1 AS history", -1, &attach, nil) == SQLITE_OK,
              sqlite3_bind_text(attach, 1, paths[1].absoluteString + "?mode=ro", -1,
                                unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
              sqlite3_step(attach) == SQLITE_DONE, sqlite3_db_readonly(db, "history") == 1
        else { throw Failure.incompatible }
        let hasRecency = sqlite3_table_column_metadata(db,"main","threads","recency_at_ms",
            nil,nil,nil,nil,nil) == SQLITE_OK
        let hasPath = sqlite3_table_column_metadata(db,"main","threads","rollout_path",
            nil,nil,nil,nil,nil) == SQLITE_OK
        historyKey = hasPath && hasRecency ? Self.segmentKey : "s.id"
        let list = query(expanded:true,hasRecency:hasRecency)
        let folded = query(expanded:false,hasRecency:false)
        guard sqlite3_prepare_v2(db,folded,-1,&scan,nil) == SQLITE_OK,
              sqlite3_prepare_v2(db,list,-1,&listScan,nil) == SQLITE_OK else { throw Failure.incompatible }
        // An unsupported activity schema should not break the session count.
        _ = sqlite3_prepare_v2(db, Self.actionQuery, -1, &actionScan, nil)
        _ = sqlite3_prepare_v2(db, Self.pendingQuery, -1, &pendingScan, nil)
        _ = sqlite3_prepare_v2(db, Self.locationQuery, -1, &locationScan, nil)
        identity = ids
    }

    /// Some clients project open requests onto the associated tool item.
    /// Inspect only the live turn, even while folded. Never infer an approval
    /// from inProgress, a review score, a command string or a missing exit code.
    private static let pendingQuery = """
    SELECT rollout_ordinal, json_extract(item_json,'$.status')
    FROM history.thread_items
    WHERE thread_id=?1 AND turn_id=?2 AND completed_at_ms IS NULL
      AND item_type IN ('commandExecution','fileChange','mcpToolCall','dynamicToolCall','requestUserInput','permissionsRequest')
      AND CASE WHEN length(CAST(item_json AS BLOB)) BETWEEN 2 AND 1048576
               THEN CASE WHEN json_valid(item_json) THEN json_extract(item_json,'$.status') END END
          IN ('waitingOnApproval','pendingApproval','awaitingApproval','waitingOnUserInput','awaitingInput')
    ORDER BY rollout_ordinal DESC LIMIT 128
    """
    private static let locationQuery = """
    SELECT s.rollout_path,t.rollout_byte_offset
    FROM main.threads s JOIN history.thread_turns t ON t.thread_id=?3
    WHERE s.id=?1 AND t.turn_id=?2 AND t.rollout_byte_offset IS NOT NULL
          AND length(CAST(s.rollout_path AS BLOB)) BETWEEN 1 AND 4096
    """
    private func scanTurn(_ statement:OpaquePointer?,thread:String,turn:String,historyID:String?=nil,
                          each:(OpaquePointer)->Void) {
        guard let stmt=statement else {return}
        defer {sqlite3_reset(stmt);sqlite3_clear_bindings(stmt)}
        let copy=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt,1,thread,-1,copy)==SQLITE_OK,
              sqlite3_bind_text(stmt,2,turn,-1,copy)==SQLITE_OK else {return}
        if let historyID,sqlite3_bind_text(stmt,3,historyID,-1,copy) != SQLITE_OK {return}
        while sqlite3_step(stmt)==SQLITE_ROW {each(stmt)}
    }
    private func pendingItems(thread:String,turn:String)->[WaitRequest] {
        var requests=[WaitRequest]()
        scanTurn(pendingScan,thread:thread,turn:turn) { stmt in
            guard let status=sqlite3_column_text(stmt,1),
                  let kind=WaitRequest.Kind(flag:String(cString:status)) else {return}
            requests.append(WaitRequest(kind:kind,id:"\(turn)/item/\(sqlite3_column_int64(stmt,0))"))
        }
        return requests
    }
    private func clean(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    func read(now: Date = Date(), desktopLaunch: Date? = nil, desktopClosed: Bool = false,
              expanded: Bool = false, sshRuns:[String:SSHRun] = [:]) throws -> [Session] {
        let marks = desktopClosed ? SidebarReadState() : SidebarReadState.load(home:home)
        readStateAvailable = marks.available
        // Use the same optional desktop index for SSH rows and corroboration of
        // local activity. A desktop marker by itself never creates a session.
        var activeLocal = [String:Int64]()
        let remote = desktopClosed ? [] : readDesktopIndex(now:now,desktopLaunch:desktopLaunch,
            expanded:expanded,marks:marks,activeLocal:&activeLocal,sshRuns:sshRuns)
        let local = try readLocal(now:now,desktopLaunch:desktopLaunch,desktopClosed:desktopClosed,
                                  expanded:expanded,marks:marks,activeLocal:activeLocal)
        guard !remote.isEmpty else { return local }
        let combined = local + remote
        guard expanded else { return combined }
        return combined.sorted {
            $0.orderTime == $1.orderTime ? $0.key > $1.key : $0.orderTime > $1.orderTime
        }
    }

    /// Desktop sessions from before an app restart can be orphaned. Other clients are filtered by freshness.
    private func readLocal(now:Date,desktopLaunch:Date?,desktopClosed:Bool,expanded:Bool,
                           marks:SidebarReadState,activeLocal:[String:Int64]) throws -> [Session] {
        do {
            try prepare()
            guard let statement = expanded ? listScan : scan else { throw Failure.incompatible }
            defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
            if !expanded, !marks.localCandidates.isEmpty,
               let json = try? JSONEncoder().encode(marks.localCandidates) {
                sqlite3_bind_text(statement,2,String(decoding:json,as:UTF8.self),-1,
                                  unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            }
            if !activeLocal.isEmpty, sqlite3_bind_parameter_count(statement) >= 3,
               let json = try? JSONEncoder().encode(activeLocal) {
                sqlite3_bind_text(statement,3,String(decoding:json,as:UTF8.self),-1,
                                  unsafeBitCast(-1,to:sqlite3_destructor_type.self))
            }
            sqlite3_bind_int64(statement, 1, Int64(now.timeIntervalSince1970) - 86400)
            func string(_ index: Int32) -> String {
                guard let p = sqlite3_column_text(statement,index) else { return "" }
                return String(cString:p)
            }
            var sessions: [Session] = []
            var inputs=[String:WaitingStream.Source]()
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    let updated = Date(timeIntervalSince1970: sqlite3_column_double(statement,3))
                    let started = sqlite3_column_double(statement,4)
                    guard let status = Session.Status(rawValue:string(7)) else { continue }
                    let live = status == .running
                    if live && string(5) == Self.desktop {
                        if desktopClosed { continue }
                        if let launch = desktopLaunch, updated < launch.addingTimeInterval(-5) { continue }
                    }
                    let project = clean((string(2) as NSString).lastPathComponent)
                    let thread=string(0),turn=string(6),historyID=string(10)
                    if live {
                        scanTurn(locationScan,thread:thread,turn:turn,historyID:historyID) { q in
                            guard let raw=sqlite3_column_text(q,0) else {return}
                            let path=String(cString:raw)
                            guard path.utf8.count==sqlite3_column_bytes(q,0) else {return}
                            inputs[thread]=WaitingStream.Source(path:path,turn:turn,offset:sqlite3_column_int64(q,1),
                                                                segment:historyID == thread ? nil:historyID)
                        }
                    }
                    sessions.append(Session(id: thread, name: clean(string(1)),
                                            project: project.isEmpty ? tr("本机","Local") : project,
                                            started: started > 0 ? Date(timeIntervalSince1970: started) : nil,
                                            updated: live ? updated : Date(timeIntervalSince1970:sqlite3_column_double(statement,8)),
                                            action: expanded && live ? latestAction(thread:historyID,turn:turn,now:now) : .working,
                                            status:status,
                                            recentAt:Date(timeIntervalSince1970:sqlite3_column_double(statement,9)),
                                            readMarker:marks.marker(thread:thread),
                                            pending:live ? pendingItems(thread:historyID,turn:turn):[]))
                case SQLITE_DONE:
                    sqlite3_reset(statement)
                    waiting.retain(Set(inputs.keys))
                    for index in sessions.indices where sessions[index].isRunning {
                        let id=sessions[index].id
                        guard let stream=inputs[id] else {continue}
                        let events=waiting.read(stream,thread:id,now:now)
                        if !events.isEmpty {
                            // Only blocking events can stand in for a blocking
                            // history item. Muting a concurrent async prompt
                            // must never hide a real input or approval.
                            let kinds=Set(events.filter{!$0.canIgnore}.map(\.kind))
                            sessions[index].pending.removeAll{kinds.contains($0.kind)}
                            sessions[index].pending.append(contentsOf:events)
                        }
                    }
                    return sessions
                case SQLITE_BUSY, SQLITE_LOCKED: throw Failure.busy
                default: throw Failure.incompatible
                }
            }
        } catch {
            close()
            throw error
        }
    }
}

private extension SessionStore {
    /// Read only the desktop's local index. No network, remote commands,
    /// chat bodies, account identifiers or authentication material.
    func readDesktopIndex(now:Date,desktopLaunch:Date?,expanded:Bool,marks:SidebarReadState,
                          activeLocal:inout [String:Int64],sshRuns:[String:SSHRun]) -> [Session] {
        let url = home.appendingPathComponent("sqlite/codex.db")
        var handle: OpaquePointer?
        var cursor: OpaquePointer?
        defer {
            if let cursor { sqlite3_finalize(cursor) }
            if let handle { sqlite3_close_v2(handle) }
        }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(url.absoluteString + "?mode=ro",&handle,flags,nil) == SQLITE_OK,
              sqlite3_db_readonly(handle,"main") == 1,
              sqlite3_exec(handle,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil) == SQLITE_OK
        else { return [] }
        sqlite3_busy_timeout(handle,80)
        // The active table is optional and is keyed by thread ID alone. Never
        // infer a completion or a running state from the age of a catalog row.
        let canReadActivity = sqlite3_table_column_metadata(handle,"main","active_chat_turns","observed_at_ms",
            nil,nil,nil,nil,nil) == SQLITE_OK
        let liveOnly = !expanded && !marks.hasRemoteCandidates
        if !canReadActivity && liveOnly && sshRuns.isEmpty { return [] }
        let oldest = max(now.addingTimeInterval(-86400),desktopLaunch?.addingTimeInterval(-5) ?? .distantPast)
        func bindWindow(_ query:OpaquePointer?) {
            sqlite3_bind_int64(query,1,Int64(oldest.timeIntervalSince1970*1000))
            sqlite3_bind_int64(query,2,Int64(now.addingTimeInterval(5).timeIntervalSince1970*1000))
        }
        if canReadActivity {
            // A thread ID may also occur on an SSH host. In that case the
            // host-less activity table cannot safely identify the local turn.
            // Start with the small active set and group by ID to avoid a
            // per-catalog-row scan for duplicate hosts on every poll.
            let activeSQL = """
                SELECT a.thread_id, max(a.observed_at_ms)/1000
                FROM active_chat_turns a
                CROSS JOIN local_thread_catalog c ON c.thread_id=a.thread_id
                LEFT JOIN local_thread_catalog_hosts h ON h.host_id=c.host_id
                WHERE a.observed_at_ms BETWEEN ?1 AND ?2
                GROUP BY a.thread_id
                HAVING count(DISTINCT c.host_id)=1
                   AND max(h.host_kind='local' AND c.missing_candidate=0
                     AND c.source_kind IN ('vscode','cli','exec','desktop','appServer')
                     AND (c.thread_source IS NULL OR c.thread_source='user'))=1
                """
            var local:OpaquePointer?
            defer { sqlite3_finalize(local) }
            if sqlite3_prepare_v2(handle,activeSQL,-1,&local,nil)==SQLITE_OK {
                bindWindow(local)
                while sqlite3_step(local)==SQLITE_ROW {
                    guard let raw=sqlite3_column_text(local,0),sqlite3_column_bytes(local,0)==36 else {continue}
                    let id=String(cString:raw)
                    if UUID(uuidString:id) != nil {activeLocal[id]=sqlite3_column_int64(local,1)}
                }
            }
        }
        let uniqueHost = """
            NOT EXISTS (SELECT 1 FROM local_thread_catalog other
                        WHERE other.thread_id=c.thread_id AND other.host_id<>c.host_id)
            """
        let activity = canReadActivity ? """
            (SELECT max(a.observed_at_ms) / 1000.0 FROM active_chat_turns a
             WHERE a.thread_id=c.thread_id AND a.observed_at_ms BETWEEN ?1 AND ?2
             AND \(uniqueHost))
            """ : "NULL"
        let candidate = sshRuns.isEmpty ? "0" : """
            (c.thread_source='user' AND c.thread_id IN (SELECT value FROM json_each(?3)) AND \(uniqueHost))
            """
        let sql = """
            SELECT c.thread_id, c.host_id, substr(c.display_title,1,96), c.cwd, c.source_updated_at,
                   coalesce(nullif(c.source_recency_at,0),c.source_updated_at), \(activity) AS live_since,
                   \(candidate) AS has_stream
            FROM local_thread_catalog c
            JOIN local_thread_catalog_hosts h ON h.host_id=c.host_id AND h.host_kind='ssh'
            WHERE c.missing_candidate=0
              AND c.source_kind IN ('vscode','cli','exec','desktop','appServer')
              AND (c.thread_source IS NULL OR c.thread_source='user')
              \(liveOnly ? "AND (live_since IS NOT NULL OR has_stream)" : "")
            ORDER BY c.host_id,c.thread_id
            """
        guard sqlite3_prepare_v2(handle,sql,-1,&cursor,nil) == SQLITE_OK else { return [] }
        if canReadActivity { bindWindow(cursor) }
        if !sshRuns.isEmpty,let data=try? JSONEncoder().encode(Array(sshRuns.keys)) {
            sqlite3_bind_text(cursor,3,String(decoding:data,as:UTF8.self),-1,
                              unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        }
        func field(_ column:Int32) -> String {
            guard let text = sqlite3_column_text(cursor,column) else { return "" }
            return String(cString:text)
        }
        var items: [Session] = []
        while true {
            switch sqlite3_step(cursor) {
            case SQLITE_ROW:
                let id = field(0), host = clean(field(1))
                guard UUID(uuidString:id) != nil, !host.isEmpty else { continue }
                let updated = Date(timeIntervalSince1970:sqlite3_column_double(cursor,4))
                let recency = Date(timeIntervalSince1970:sqlite3_column_double(cursor,5))
                var since:Date?
                if sqlite3_column_type(cursor,6) != SQLITE_NULL {
                    since=Date(timeIntervalSince1970:sqlite3_column_double(cursor,6))
                } else if sqlite3_column_int(cursor,7)==1,let run=sshRuns[id],
                          run.visible(at:now,launch:desktopLaunch,updated:updated) {
                    since=run.started
                }
                let live = since != nil
                let marker = marks.marker(thread:id,host:host)
                guard expanded || live || marker == .unread else { continue }
                let project = clean((field(3) as NSString).lastPathComponent)
                items.append(Session(id:id,name:clean(field(2)),project:project.isEmpty ? "SSH" : project,
                    started:since,updated:updated,action:SessionAction(label:tr("远端运行中","Running remotely")),
                    status:live ? .running : .indexedSSH,hostID:host,recentAt:max(since ?? recency,recency),readMarker:marker))
            case SQLITE_DONE: return items
            default: return []
            }
        }
    }
}
