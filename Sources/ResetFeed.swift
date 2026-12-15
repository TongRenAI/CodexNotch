import Foundation

/// Untrusted public text is never rendered as markup. Only links to the
/// referenced Tibo post can leave the UI. Do not infer an account credit here.
struct ResetPost: Equatable {
    enum Kind: String {
        case planned, landed, banked
        var label:String {
            switch self {
            case .planned: return tr("Tibo 预告将重置","Tibo announced a reset")
            case .landed: return tr("Tibo 已发布重置完成消息","Tibo reported a reset")
            case .banked: return tr("Tibo 提及发放重置卡","Tibo mentioned reset credits")
            }
        }
    }
    let id:String
    let date:Date
    let kind:Kind
    let quote:String
    let target:Date?
    let approximate:Bool

    // Accept an explicit Pacific clock only. Don't turn "soon", "EOD" or a hint into a deadline.
    private static func statedTarget(_ line:String,posted:Date) -> Date? {
        let pattern = #"\b(?:by|around|at|before)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s*(pst|pdt|pt)\b"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) else { return nil }
        func capture(_ i:Int) -> String? { Range(match.range(at:i),in:line).map { String(line[$0]) } }
        guard let h = Int(capture(1) ?? ""),h>0,h<=12,let minute = Int(capture(2) ?? "0"), (0..<60).contains(minute) else { return nil }
        let tz = capture(4)
        let hour = h%12 + (capture(3) == "pm" ? 12:0)
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = tz == "pt" ? TimeZone(identifier:"America/Los_Angeles")! :
            TimeZone(secondsFromGMT:tz == "pdt" ? -7*3600:-8*3600)!
        let day = cal.date(byAdding:.day,value:line.contains("tomorrow") ? 1:0,to:posted) ?? posted
        guard let deadline = cal.date(bySettingHour:hour,minute:minute,second:0,of:day),
              (0...36*3600).contains(deadline.timeIntervalSince(posted)) else { return nil }
        return deadline
    }
    var url:URL { URL(string:"https://x.com/thsottiaux/status/"+id)! }
    func relevant(at now:Date) -> Bool {
        if let target,now > target.addingTimeInterval(approximate ? 3600:0) { return false }
        return (-120...(kind == .planned ? 36*3600.0 : 24*3600.0)).contains(now.timeIntervalSince(date))
    }

    init?(id:String, link:String, date:Date, text:String) {
        guard (16...21).contains(id.utf8.count), id.utf8.allSatisfy({ (48...57).contains($0) }),
              link == "https://x.com/thsottiaux/status/"+id,
              !text.isEmpty, text.utf8.count <= 12000 else { return nil }
        // Cross-check the time embedded in the post ID. A recycled old quote
        // with the feed's current fetch timestamp must not look like a new post.
        guard let number = UInt64(id),
              abs(TimeInterval((number >> 22) + 1288834974657)/1000-date.timeIntervalSince1970) <= 120 else { return nil }
        let excerpt = text.split(whereSeparator: { $0.isWhitespace }).filter {
            !$0.hasPrefix("https://") && !$0.hasPrefix("http://")
        }.joined(separator:" ")
        let line = excerpt.lowercased().replacingOccurrences(of:"’",with:"'")
        func match(_ regex:String) -> Bool { line.range(of:regex,options:.regularExpression) != nil }
        guard match(#"\bresets?\b|\bresetting\b"#), !line.contains("?"),
              !match(#"\b(no|never|not|won't|can't|cannot|maybe|might|would|could|wish|rumor|hoping|cancelled|canceled|joke|fake|if)\b|\b(claude|gemini|password|referral|giveaway|raffle|trial codes?|individual account)\b"#) else { return nil }
        if match(#"\bbanked (?:usage |limit )?resets?\b"#) {
            guard match(#"\b(credit|grant|granting|provide|giving|everyone|all users|all paid|activated|online|deposited|rolling out|lands?|available)\b"#) else { return nil }
            kind = .banked
        } else if match(#"\b(?:global |usage |limit )?reset (?:will |is )?(?:lands?\b|landing\b|coming\b|tomorrow\b|today\b|in \d|by\b|scheduled\b|tonight\b)|\b(?:today|tomorrow|tonight),? we (?:will )?reset\b|\bwe(?:'ll| will) (?:be )?reset(?:ting)? (?:again|(?:codex |all |the |your |usage |rate |weekly )*limits?|everyone)|\breset(?:ting)? (?:everyone|all users)(?:'s)? .{0,32}(?:today|tomorrow|tonight|by |in \d)"#) {
            kind = .planned
        } else if match(#"\breset (?:has |is |was )?(?:landed|done|complete|completed|live|finished|propagated)\b|\b(?:we(?:'ve| have) reset (?:codex |all |the |your |usage |rate |weekly )*limits?|usage limits (?:have been|were) reset)\b"#) {
            kind = .landed
        } else { return nil }
        self.id = id
        self.date = date
        quote = String(excerpt.prefix(480))
        target = kind == .planned ? Self.statedTarget(line,posted:date) : nil
        approximate = line.contains("around")
    }
}

/// Public posts are independent of the account and the desktop's chat receipts.
/// Only a bounded list of public post IDs is persisted, never quotes or links.
struct NewsReceipts {
    static let key="v112.posts.read"
    static let dwell:TimeInterval=1
    private(set) var ids:[String]
    private var visible:(id:String,since:Date)?
    init(ids:[String]=[]) {
        self.ids=Array(ids.suffix(64).filter {
            (16...21).contains($0.utf8.count) && $0.utf8.allSatisfy{(48...57).contains($0)}
        })
    }
    func hasRead(_ post:ResetPost)->Bool {ids.contains(post.id)}
    @discardableResult
    mutating func markRead(_ post:ResetPost,now:Date)->Bool {
        guard post.relevant(at:now),!hasRead(post) else {return false}
        ids=Array((ids+[post.id]).suffix(64))
        visible=nil
        return true
    }
    /// A click on a different page, a brief peek, a dropped feed or a new
    /// announcement interrupts the dwell. Never transfer a read to another post.
    mutating func observe(_ post:ResetPost?,displayed:Bool,now:Date)->Bool {
        guard displayed,let post,post.relevant(at:now),!hasRead(post) else {visible=nil;return false}
        guard let current=visible,current.id==post.id,current.since<=now else {
            visible=(post.id,now)
            return false
        }
        if now.timeIntervalSince(current.since)<Self.dwell {return false}
        return markRead(post,now:now)
    }
}

enum ResetSource: CaseIterable, Hashable {
    case feed, radar
    var url:URL {
        URL(string:self == .feed ? "https://codex-reset.com/api/feed" : "https://codexradar.com/")!
    }
    var name:String { self == .feed ? "Codex Reset" : "Codex Radar" }
    var interval:TimeInterval { self == .feed ? 600 : 1800 }
    var maxBytes:Int { self == .feed ? 1_048_576 : 6_291_456 }

    private static func date(_ string:String) -> Date? {
        let format = ISO8601DateFormatter()
        if string.contains(".") { format.formatOptions.insert(.withFractionalSeconds) }
        return format.date(from:string)
    }
    /// nil = unknown/unavailable. An empty array means a readable source without
    /// any recognized posts. A probability or crowd vote can't create an alert.
    func posts(in data:Data, now:Date) -> [ResetPost]? {
        guard data.count <= maxBytes else { return nil }
        switch self {
        case .feed:
            guard let root = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                  root["version"] as? Int == 1,root["stale"] as? Bool == false,
                  (root["profile"] as? [String:Any])?["handle"] as? String == "thsottiaux",
                  let raw = root["fetched_at"] as? String, let when = Self.date(raw),
                  (-120...2700).contains(now.timeIntervalSince(when)),
                  let rows = root["tweets"] as? [[String:Any]], !rows.isEmpty else { return nil }
            var items = [ResetPost](), readable = false
            for row in rows.prefix(200) {
                guard let id = row["id"] as? String, let link = row["url"] as? String,let at = row["at"] as? String,
                      let date = Self.date(at), let text = row["text"] as? String else { continue }
                readable = true
                if let post = ResetPost(id:id,link:link,date:date,text:text) { items.append(post) }
            }
            return readable ? items : nil
        case .radar:
            guard let html = String(data:data,encoding:.utf8),html.contains("TIBO UPDATES") else { return nil }
            let parts = html.components(separatedBy:"data-tibo-post-id=\"").dropFirst().prefix(100)
            var items = [ResetPost](), readable = false
            for part in parts {
                let body = String(part.prefix(20000)).components(separatedBy:"</li>")[0]
                func field(_ start:String,_ end:String) -> String? {
                    guard let a = body.range(of:start)?.upperBound,let b = body[a...].range(of:end)?.lowerBound else { return nil }
                    return String(body[a..<b])
                }
                let id = String(body.prefix(while: { $0 != "\"" }))
                guard let link = field("href=\"","\""), let raw = field("datetime=\"","\""), let date = Self.date(raw),
                      let paragraph = field("class=\"reset-tibo-post-original\"","</p>"),
                      let english = paragraph.components(separatedBy:"</b>").last, paragraph.contains("</b>") else { continue }
                readable = true
                let text = english.replacingOccurrences(of:"<br>",with:" ").replacingOccurrences(of:"&#x27;",with:"'")
                    .replacingOccurrences(of:"&amp;",with:"&").replacingOccurrences(of:"&quot;",with:"\"")
                if let post = ResetPost(id:id,link:link,date:date,text:text) { items.append(post) }
            }
            return readable ? items : nil
        }
    }
}

/// Opt-in only. An ephemeral GET has no account data, cookies, request body or
/// custom referrer. Refuse redirects and cap response size while streaming.
final class ResetFeed: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private var jobs = [ResetSource:Task<Void,Never>]()
    private var next = [ResetSource:Date]()
    private var last = [ResetSource:Date]()
    private var candidates = [ResetSource:[ResetPost]]()
    private var generation = 0
    var changed: ((ResetPost?,Date?,String?)->Void)?

    func stop() {
        generation += 1
        jobs.values.forEach { $0.cancel() }
        jobs.removeAll()
        next.removeAll()
        last.removeAll()
        candidates.removeAll()
    }
    func check(at now:Date, force:Bool = false) -> Bool {
        var started = false
        for source in ResetSource.allCases {
            let scheduled = next[source] ?? .distantPast
            guard jobs[source] == nil, scheduled <= now || scheduled.timeIntervalSince(now)>source.interval+10 ||
                    (force && scheduled.timeIntervalSince(now)<source.interval-60) else { continue }
            started = true
            next[source] = now.addingTimeInterval(source.interval)
            let token = generation
            jobs[source] = Task.detached(priority:.utility) { [weak self] in
                guard let self else { return }
                let items = try? await self.download(source)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.generation == token else { return }
                    self.jobs[source] = nil
                    let now = Date()
                    self.candidates[source] = items
                    self.last[source] = items == nil ? nil : now
                    // Coalesce the fast and slow source before surfacing a post. A previous
                    // announcement must not outrank a later completion from the second source.
                    guard self.jobs.isEmpty else { return }
                    let active = self.candidates.flatMap { src,posts in
                        now.timeIntervalSince(self.last[src] ?? .distantPast) <= src.interval+120 ? posts : []
                    }
                    let newest = active.filter { $0.date <= now.addingTimeInterval(120) }.max { $0.date < $1.date }
                    let selected = newest.flatMap { $0.relevant(at:now) ? $0 : nil }
                    let label = self.last.keys.map(\.name).sorted().joined(separator:" · ")
                    self.changed?(selected,self.last.values.max(),label.isEmpty ? nil : label)
                }
            }
        }
        return started
    }
    private func download(_ source:ResetSource) async throws -> [ResetPost]? {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 14
        config.timeoutIntervalForResource = 24
        let session = URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(from:source.url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, response.url == source.url,
              response.expectedContentLength <= source.maxBytes else { return nil }
        var data = Data()
        for try await byte in bytes {
            if data.count >= source.maxBytes { return nil }
            data.append(byte)
        }
        return source.posts(in:data,now:Date())
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
