import Foundation

/// Describe only the kind and outcome of the current turn's last public action.
/// Never interpolate a command, message, URL or search query into the panel.
struct SessionAction: Equatable {
    let label: String
    var warning = false
    static let working = SessionAction(label:tr("正在处理","Working"))

    static func labelFor(kind: String, status: String, detail: String, completionAge: TimeInterval?) -> SessionAction {
        let finished = completionAge != nil
        if ["failed","error"].contains(status) {
            // Some commands enter the index only when they finish. Never let a
            // previous step look like a persistent failure of a running thread.
            guard let age = completionAge, (0..<5).contains(age) else { return .working }
            switch kind {
            case "commandExecution": return SessionAction(label:tr("上条命令失败","Last command failed"),warning:true)
            case "fileChange": return SessionAction(label:tr("上次修改失败","Last edit failed"),warning:true)
            default: return SessionAction(label:tr("上一步未成功","Last step failed"),warning:true)
            }
        }
        if ["declined","cancelled","canceled","interrupted"].contains(status) {
            return SessionAction(label:tr("上一步已取消","Last step canceled"))
        }
        if !finished && ["waitingOnApproval","awaitingApproval","pendingApproval"].contains(status) {
            return SessionAction(label:tr("等待确认","Waiting for approval"),warning:true)
        }
        if !finished && ["waitingOnUserInput","awaitingInput"].contains(status) {
            return SessionAction(label:tr("等待输入","Waiting for input"),warning:true)
        }
        let done = finished || ["completed","succeeded"].contains(status)
        let live = ["inProgress","running","started"].contains(status)
        func action(_ present:String,_ past:String) -> SessionAction {
            if done { return SessionAction(label:past) }
            return live ? SessionAction(label:present) : .working
        }
        switch kind {
        case "commandExecution":
            switch detail {
            case "read": return action(tr("正在读取文件","Reading a file"),tr("已读取文件","Read a file"))
            case "listFiles": return action(tr("正在查看目录","Listing files"),tr("已查看目录","Listed files"))
            case "search": return action(tr("正在搜索文件","Searching files"),tr("已搜索文件","Searched files"))
            default: return action(tr("正在运行命令","Running a command"),tr("已运行命令","Ran a command"))
            }
        case "fileChange": return action(tr("正在修改文件","Editing a file"),tr("已修改文件","Edited a file"))
        case "webSearch":
            if detail == "openPage" { return action(tr("正在打开网页","Opening a web page"),tr("已打开网页","Opened a web page")) }
            if detail == "findInPage" { return action(tr("正在查找网页内容","Searching a page"),tr("已查找网页内容","Searched a page")) }
            return action(tr("正在搜索网页","Searching the web"),tr("已搜索网页","Searched the web"))
        case "mcpToolCall","dynamicToolCall","functionCallOutput":
            return action(tr("正在调用工具","Using a tool"),tr("已调用工具","Used a tool"))
        case "imageView": return action(tr("正在查看图片","Viewing an image"),tr("已查看图片","Viewed an image"))
        case "imageGeneration": return action(tr("正在生成图片","Generating an image"),tr("已生成图片","Generated an image"))
        case "contextCompaction": return action(tr("正在整理上下文","Compacting context"),tr("已整理上下文","Compacted context"))
        case "agentMessage": return action(tr("正在回复","Writing a reply"),tr("已更新进度","Updated progress"))
        case "plan": return action(tr("正在制定计划","Planning"),tr("已更新计划","Updated the plan"))
        default: return .working
        }
    }
}

/// Only opaque request identifiers and timing cross the UI boundary.
/// A session can have more than one outstanding question, but counts once.
struct WaitRequest:Equatable {
    enum Kind {
        case input, approval
        var label:String { self == .input ? tr("等待输入","Waiting for input"):tr("等待审批","Waiting for approval") }
        init?(flag:String) {
            switch flag {
            case "waitingOnUserInput","awaitingInput":self = .input
            case "waitingOnApproval","pendingApproval","awaitingApproval":self = .approval
            default:return nil
            }
        }
    }
    let kind:Kind
    let id:String
    var since:Date?
    // An async question can coexist with work in this very same thread.
    var nonblocking = false
    var canIgnore:Bool { kind == .input && nonblocking }
}

/// A control or open menu must stay bound to the exact question it displayed.
/// The request ID includes the turn. The session key includes the host.
struct QuestionChoice:Equatable {
    let session:String
    let request:WaitRequest
    let ignored:Bool
}

enum ActivityDisplay {
    case idle, running, waiting, mixed
    var orange:Bool { self == .waiting || self == .mixed }
    var spinning:Bool { self == .running || self == .mixed }
}

/// A top-level conversation. Do not retain prompts, messages or the full cwd.
struct Session: Equatable {
    let id: String
    let name: String
    let project: String
    let started: Date?
    let updated: Date
    var action: SessionAction = .working

    var link: URL? {
        guard UUID(uuidString: id) != nil else { return nil }
        return URL(string: "codex://threads/\(id)")
    }
    var shortID: String { String(id.suffix(5)).uppercased() }
    var title: String { name.isEmpty ? tr("会话 · \(shortID)","Thread · \(shortID)") : name }
    func elapsed(at time: Date) -> String {
        guard let start = started else { return "—" }
        return Self.duration(time.timeIntervalSince(start))
    }
    private static func duration(_ value:TimeInterval)->String {
        let seconds = max(Int(value), 0)
        if seconds < 3600 { return String(format: "%02d:%02d", seconds / 60, seconds % 60) }
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
    enum Status: String {
        case running = "inProgress"
        case completed, interrupted, failed, indexedSSH
        var label: String {
            switch self {
            case .running: return tr("运行中","Running")
            case .completed: return tr("已完成","Completed")
            case .interrupted: return tr("已中断","Interrupted")
            case .failed: return tr("失败","Failed")
            case .indexedSSH: return tr("SSH 会话","SSH thread")
            }
        }
    }
    var status: Status = .running
    var hostID: String? = nil
    var recentAt: Date? = nil
    enum ReadMarker {
        case read, unread, unknown
        var label:String {
            switch self {
            case .read:return tr("已读","Read")
            case .unread:return tr("未读","Unread")
            case .unknown:return tr("未读状态暂不可用","Read status unavailable")
            }
        }
    }
    var readMarker: ReadMarker = .unknown
    var pending = [WaitRequest]()
    var ignoredQuestions = [WaitRequest]()
    var questionChoices:[QuestionChoice] {
        guard isRunning else {return []}
        let visible=pending.filter(\.canIgnore).map { QuestionChoice(session:key,request:$0,ignored:false) }
        let muted=ignoredQuestions.filter(\.canIgnore).map { QuestionChoice(session:key,request:$0,ignored:true) }
        return (visible+muted).sorted {
            if $0.ignored != $1.ignored {return !$0.ignored}
            let a=$0.request, b=$1.request
            return a.since==b.since ? a.id<b.id : (a.since ?? .distantPast)>(b.since ?? .distantPast)
        }
    }
    var needsUser:Bool { isRunning && !pending.isEmpty }
    var hasAsyncQuestion:Bool { needsUser && pending.allSatisfy(\.canIgnore) }
    var executing:Bool { isRunning && (!needsUser || hasAsyncQuestion) }
    var waitingLabel:String? {
        guard needsUser,let first=pending.first else {return nil}
        if hasAsyncQuestion { return tr("运行中 · 提问待回执","Running · Reply unconfirmed") }
        return pending.contains(where:{$0.kind != first.kind}) ? tr("等待输入和审批","Waiting for input and approval"):first.kind.label
    }
    func waitDuration(at now:Date)->String? {
        guard let start=pending.compactMap(\.since).min(),start<=now else {return nil}
        return Self.duration(now.timeIntervalSince(start))
    }
    var isUnread: Bool { readMarker == .unread }
    // The same UUID on two hosts must not rebind an existing click target.
    var key: String { hostID.map { $0 + "/" + id } ?? id }
    var hostLabel: String? {
        guard let hostID else { return nil }
        return hostID.split(separator:":",maxSplits:1).last.map(String.init) ?? hostID
    }
    var orderTime: Date { recentAt ?? started ?? updated }
    var isRunning: Bool { status == .running }

    func timestamp(now: Date) -> String {
        let ended = updated
        let calendar = Calendar.autoupdatingCurrent
        let clock = Readout.clockFormat.string(from:ended)
        if calendar.isDate(ended, inSameDayAs:now) { return clock }
        if let day = calendar.date(byAdding:.day,value:-1,to:now),
           calendar.isDate(ended,inSameDayAs:day) { return tr("昨天 ","Yesterday ") + clock }
        if calendar.isDate(ended,equalTo:now,toGranularity:.year) {
            return Self.shortDate.string(from:ended)
        }
        return Self.longDate.string(from:ended)
    }
    private static let shortDate = Readout.formatter(Language.datePattern)
    private static let longDate = Readout.formatter("yyyy/MM/dd")
}

/// One snapshot, one row per thread. Folded snapshots keep only running or unread conversations.
enum Activity: Equatable {
    case loading, ready([Session]), unavailable
    var sessions: [Session] {
        if case let .ready(value) = self { return value }
        return []
    }
    var running: [Session] { sessions.filter(\.isRunning) }
    var pendingCount:Int { sessions.lazy.filter(\.needsUser).count }
    var display:ActivityDisplay {
        let anyActive=sessions.contains(where:\.executing)
        if sessions.contains(where:\.needsUser) {return anyActive ? .mixed:.waiting}
        return anyActive ? .running:.idle
    }
    var unreadCount: Int { sessions.lazy.filter(\.isUnread).count }
    var compact: Activity {
        if case .ready(let rows) = self { return .ready(rows.filter { $0.isRunning || $0.isUnread }) }
        return self
    }
    var liveIDs: Set<String> { Set(running.map(\.key)) }
    var counter: String {
        switch self {
        case .ready:
            let count = running.count
            return count > 99 ? "99+" : String(count)
        case .loading, .unavailable: return "—"
        }
    }
    var caption: String {
        switch self {
        case .loading: return tr("读取中","Loading")
        case .unavailable: return tr("状态未知","Status unknown")
        case .ready(let rows):
            let count = running.count
            let waiting = pendingCount
            if waiting>0 {
                let running=rows.filter(\.executing).count
                if rows.contains(where:\.hasAsyncQuestion) {
                    return tr("共 \(count) 个未结束，\(running) 个运行中，\(waiting) 个有提问或审批待确认，已答复的提问可能仍在同步",
                              "\(count) active, \(running) running, \(waiting) with unconfirmed questions or approvals. Replies may still be syncing.")
                }
                let detail=rows.compactMap(\.waitingLabel)
                let label=Set(detail).count==1 ? detail[0] : tr("待处理","Pending")
                return running==0 ? tr("\(waiting) 个会话\(label)","\(label) · \(waiting)") : tr("共 \(count) 个未结束，\(running) 个运行中，\(waiting) 个\(label)","\(count) active, \(running) running · \(label) · \(waiting)")
            }
            switch count {
            case 0: return tr("空闲","Idle")
            case 1: return tr("运行中","Running")
            case 2...99: return tr("\(count) 个运行中","\(count) running")
            default: return tr("99+ 运行中","99+ running")
            }
        }
    }
}

enum QuotaError: Error, Equatable {
    case noClient, notSignedIn, unavailable, noWeeklyWindow, timeout, expired
    var text: String {
        switch self {
        case .noClient: return tr("未找到本机的 Codex 客户端","Codex client not found")
        case .notSignedIn: return tr("请检查 ChatGPT 登录状态","Check ChatGPT sign-in")
        case .noWeeklyWindow: return tr("账号未返回周限额","No weekly limit reported")
        case .timeout: return tr("查询超时，请稍后刷新","Timed out. Refresh to retry.")
        case .expired: return tr("已到重置时间，请刷新","Reset due. Refresh to check.")
        case .unavailable: return tr("暂时无法获取周额度","Weekly limit unavailable")
        }
    }
}

struct Weekly: Equatable {
    let remaining: Int
    let resets: Date?
    let checked: Date

    func valid(at now: Date) -> Bool { resets.map { $0 > now } ?? true }

    /// Primary and secondary are not names for fixed durations. Only use the Codex 7-day bucket.
    static func parse(_ response: [String: Any], now: Date) throws -> Weekly {
        if response["error"] != nil { throw QuotaError.unavailable }
        guard let result = response["result"] as? [String: Any] else { throw QuotaError.unavailable }
        let bucket: [String: Any]?
        if let byID = result["rateLimitsByLimitId"] as? [String: Any], !byID.isEmpty {
            bucket = byID["codex"] as? [String: Any]
        } else {
            bucket = result["rateLimits"] as? [String: Any]
        }
        guard let limits = bucket, (limits["limitId"] as? String ?? "codex") == "codex"
        else { throw QuotaError.noWeeklyWindow }
        for slot in ["primary", "secondary"] {
            guard let window = limits[slot] as? [String: Any],
                  (window["windowDurationMins"] as? Int) == 10080,
                  let used = (window["usedPercent"] as? NSNumber)?.doubleValue, used.isFinite
            else { continue }
            let epoch = (window["resetsAt"] as? NSNumber)?.doubleValue
            let reset = epoch.map { Date(timeIntervalSince1970: $0) }
            let value = Weekly(remaining: Int(min(100, max(0, 100 - used)).rounded()),
                               resets: reset, checked: now)
            if !value.valid(at: now) { throw QuotaError.expired }
            return value
        }
        throw QuotaError.noWeeklyWindow
    }
}

struct Readout: Equatable {
    var activity: Activity = .loading
    var weekly: Weekly?
    var refreshing = false
    var problem: QuotaError?
    var now = Date()
    // Reserve the same number of rows while the first expanded read is in flight.
    static let recentLimit = 10
    var waitingForList = false
    var readStateAvailable = true
    var listActivity: Activity { waitingForList ? .loading : activity }
    var rowCount: Int { waitingForList ? Self.recentLimit : activity.sessions.count }

    var visibleQuota: Weekly? {
        guard let quota = weekly, quota.valid(at: now),
              now.timeIntervalSince(quota.checked) < 1800 else { return nil }
        return quota
    }
    var stale: Bool { problem != nil || weekly.map { now.timeIntervalSince($0.checked) > 420 } == true }
    var quotaLabel: String { visibleQuota.map { "\($0.remaining)%" } ?? "—" }
    var resetLabel: String {
        guard let value = visibleQuota else {
            return problem?.text ?? (refreshing ? tr("正在读取本周额度…","Checking usage…") : tr("等待刷新","Waiting for refresh"))
        }
        guard let date = value.resets else { return tr("暂无重置时间","No reset time") }
        return tr("\(Self.resetFormat.string(from: date)) 重置","Resets \(Self.resetFormat.string(from: date))")
    }
    var freshness: String {
        if refreshing { return tr("正在刷新…","Refreshing…") }
        guard let date = visibleQuota?.checked else { return problem == nil ? tr("等待更新","Waiting for update") : tr("未更新","No update yet") }
        return (stale ? tr("上次 ","Last read at ") : tr("更新于 ","Updated at ")) + Self.clockFormat.string(from: date)
    }
    fileprivate static func formatter(_ format: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Language.locale
        d.timeZone = .autoupdatingCurrent
        d.dateFormat = format
        return d
    }
    static let clockFormat = formatter("HH:mm")
    static let questionClock = formatter("HH:mm:ss")
    static let resetFormat = formatter(Language.datePattern)
}
