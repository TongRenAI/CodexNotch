import Foundation
import SQLite3

/// The desktop sidebar records unread thread IDs per identity and host. Backend
/// read receipts and the JSON migration copy can disagree with that sidebar.
struct SidebarReadState {
    private struct Value: Decodable {
        let version: Int
        let unreadByIdentity: [String: [String: [String]]]
    }
    private var unread: [String:Set<String>] = [:]
    private(set) var available = false

    static func load(home: URL) -> SidebarReadState {
        let path = home.appendingPathComponent(".codex-global-state.sqlite")
        var handle: OpaquePointer?
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement); if let handle { sqlite3_close_v2(handle) } }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(path.absoluteString + "?mode=ro",&handle,flags,nil) == SQLITE_OK,
              sqlite3_db_readonly(handle,"main") == 1 else { return SidebarReadState() }
        sqlite3_busy_timeout(handle,80)
        let sql = """
        SELECT value FROM settings
        WHERE scope='global' AND key='electron-thread-read-state-v1'
          AND length(CAST(value AS BLOB)) BETWEEN 2 AND 4194304
        LIMIT 1
        """
        guard sqlite3_exec(handle,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil) == SQLITE_OK,
              sqlite3_prepare_v2(handle,sql,-1,&statement,nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let ptr = sqlite3_column_blob(statement,0) else {
            return SidebarReadState()
        }
        return decode(Data(bytes:ptr,count:Int(sqlite3_column_bytes(statement,0))))
    }

    static func decode(_ bytes: Data) -> SidebarReadState {
        var state = SidebarReadState()
        guard let record = try? JSONDecoder().decode(Value.self,from:bytes), record.version == 1,
              record.unreadByIdentity.count == 1, let buckets = record.unreadByIdentity.values.first else {
            // Never merge unread lists belonging to different accounts.
            return state
        }
        for (scope,ids) in buckets {
            // SSH host IDs contain colons. Only the final suffix is a namespace.
            guard let split = scope.lastIndex(of:":"), split > scope.startIndex else { continue }
            let suffix = scope[scope.index(after:split)...]
            guard suffix.count == 64 && suffix.allSatisfy(\.isHexDigit) else { continue }
            let host = String(scope[..<split])
            state.unread[host,default:[]].formUnion(ids.lazy.filter { UUID(uuidString:$0) != nil }
                                                        .map { $0.lowercased() })
        }
        state.available = !state.unread.isEmpty
        return state
    }

    func marker(thread: String, host: String = "local") -> Session.ReadMarker {
        guard let ids = unread[host] else { return .unknown }
        return ids.contains(thread.lowercased()) ? .unread : .read
    }

    /// Compact queries filter candidates again through the normal session
    /// predicates. Index-only rows, archived chats and hidden helpers never count.
    var localCandidates: Set<String> { unread["local"] ?? [] }
    var hasRemoteCandidates: Bool { unread.contains { $0.key != "local" && !$0.value.isEmpty } }
}
