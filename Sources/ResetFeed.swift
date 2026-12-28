import Foundation

/// Untrusted public text is never rendered as markup. Only links to the
/// referenced Tibo post can leave the UI. Do not infer an account credit here.
struct ResetPost: Equatable {
    enum Kind: String {
        case planned, landed, banked, hint
        var label:String {
            switch self {
            case .planned: return tr("Tibo 预告将重置","Tibo announced a reset")
            case .landed: return tr("Tibo 已发布重置完成消息","Tibo reported a reset")
            case .banked: return tr("Tibo 提及发放重置卡","Tibo mentioned reset credits")
            case .hint: return tr("Tibo 动态 · 可能重置","Tibo · Possible reset")
            }
        }
    }
    let id:String
    let date:Date
    let kind:Kind
    let quote:String
    // 预告按事件时间失效。只有“明天”时，跨入美西当天就不再保证事件仍在未来。
    // 这里的日期边界只用于撤下提示，不能当成实际重置时刻展示。
    private enum Forecast:Equatable {
        case at(Date), by(Date), around(Date), tomorrow(Date)
        var cutoff:Date {
            switch self {
            case .at(let t), .by(let t), .around(let t), .tomorrow(let t): return t
            }
        }
    }
    private let forecast:Forecast?
    var target:Date? {
        if case .tomorrow = forecast { return nil }
        return forecast?.cutoff
    }
    var approximate:Bool {
        if case .around = forecast { return true }
        return false
    }
    func timing(_ formatter:DateFormatter) -> String? {
        guard let forecast else { return nil }
        let time = formatter.string(from:forecast.cutoff)
        switch forecast {
        case .tomorrow(let day):
            let label = Self.pacificDay.string(from:day)
            return tr("美西 \(label)，时间待定","\(label) PT, time TBD")
        case .at: return time
        case .by: return tr("\(time) 前","by \(time)")
        case .around: return tr("\(time) 左右","around \(time)")
        }
    }
    fileprivate static let pacific:Calendar = {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(identifier:"America/Los_Angeles")!
        return calendar
    }()
    private static let pacificDay:DateFormatter = {
        let format = DateFormatter()
        format.locale = Language.locale
        format.timeZone = pacific.timeZone
        format.dateFormat = tr("M月d日","MMM d")
        return format
    }()

    // Scope relative days and clocks to the promise. A later "see you tomorrow"
    // cannot move today's expired deadline forward by a day.
    private static func statedForecast(_ text:String,event:Range<String.Index>,posted:Date) -> Forecast? {
        let start = text[..<event.lowerBound].lastIndex(where:{ ".!;".contains($0) }).map { text.index(after:$0) } ?? text.startIndex
        var end = text[event.upperBound...].firstIndex(where:{ ".!;".contains($0) }) ?? text.endIndex
        if end < text.endIndex {
            let tail = text[text.index(after:end)...]
            if let continuation = tail.range(of:#"^\s*(?:it )?(?:lands? )?(?:by|before|at|around) \d[^.!;]*"#,options:.regularExpression) {
                end = continuation.upperBound
            }
        }
        let line = String(text[start..<end])
        guard line.range(of:#"\b(?:yesterday|ago|last night|last week|already|day after tomorrow|was pressed|was completed|finished)\b"#,
                         options:.regularExpression) == nil else { return nil }
        let tomorrow = line.range(of:#"\btomorrow\b"#,options:.regularExpression) != nil
        // “in 10 minutes” must modify the reset itself, never visibility or propagation.
        let relative = #"\breset (?:will )?(?:lands? |landing |coming )?in ([1-9]\d{0,2}) (minutes?|mins?|hours?|hrs?)\b"#
        if let regex = try? NSRegularExpression(pattern:relative),
           let match = regex.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)),
           let number = Range(match.range(at:1),in:line),let unit = Range(match.range(at:2),in:line),
           let value = Double(line[number]),!tomorrow {
            let seconds = value * (line[unit].first == "h" ? 3600:60)
            guard seconds <= 48*3600 else { return nil }
            return .at(posted.addingTimeInterval(seconds))
        }
        let pattern = #"\b(by|around|at|before)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)\s*(pst|pdt|pt)\b"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) else {
            guard tomorrow, line.range(of:#"\d|\b(?:today|tonight)\b"#,options:.regularExpression) == nil,
                  let boundary = pacific.dateInterval(of:.day,for:posted)?.end else { return nil }
            return .tomorrow(boundary)
        }
        func capture(_ i:Int) -> String? { Range(match.range(at:i),in:line).map { String(line[$0]) } }
        guard let h = Int(capture(2) ?? ""),h>0,h<=12,let minute = Int(capture(3) ?? "0"), (0..<60).contains(minute),
              !tomorrow || !line.contains("today") else { return nil }
        let hour = h%12 + (capture(4) == "pm" ? 12:0)
        var cal = pacific
        if capture(5) != "pt" { cal.timeZone = TimeZone(secondsFromGMT:capture(5) == "pdt" ? -7*3600:-8*3600)! }
        guard let day = cal.date(byAdding:.day,value:tomorrow ? 1:0,to:posted),
              let deadline = cal.date(bySettingHour:hour,minute:minute,second:0,of:day,matchingPolicy:.strict),
              cal.isDate(deadline,inSameDayAs:day), deadline > posted else { return nil }
        switch capture(1) {
        case "around": return .around(deadline)
        case "at": return .at(deadline)
        default: return .by(deadline)
        }
    }
    var url:URL { URL(string:"https://x.com/thsottiaux/status/"+id)! }
    func relevant(at now:Date) -> Bool {
        guard let forecast else { return false }
        return date <= now && now < forecast.cutoff
    }

    /// A button metaphor by itself is too ambiguous. Require a concrete trigger,
    /// a clock or quota reference, and a short delay before people see a change.
    /// Never turn a past action or a propagation delay into a scheduled reset.
    private static func rolloutHint(_ line:String, upcoming:Bool) -> Bool {
        func match(_ pattern:String) -> Bool { line.range(of:pattern,options:.regularExpression) != nil }
        guard !line.hasPrefix("@"),
              !match(#"\b(?:poll|vote|odds|probability|bet|prank|didn't|wasn't|isn't|hasn't|release|model|feature|deploy(?:ed|ment)?|update|app store|shipping|outage)\b"#),
              upcoming || match(#"\b(?:(?:something|button) (?:was |has been |just |got )*(?:pressed|pushed|clicked)|(?:pressed|pushed|hit|clicked) (?:the |a |that )?(?:big |red |magic )*button|flipped (?:the |a )?switch|switch (?:was |has been )flipped)\b"#),
              match(#"\b(?:0?[1-9]|1[0-2])(?::[0-5]\d)?\s*(?:am|pm)\s*(?:pst|pdt|pt)\b|\b(?:quota|usage limits?|rate limits?|resets?)\b"#) else { return false }
        if upcoming && match(#"\breset button\b"#) { return true }
        guard match(#"\b(?:[1-9]|[1-5]\d|60)\s*(?:mins?|minutes?)\b"#) else { return false }
        return match(#"\b(?:notice|propagat(?:e|es|ing|ion)|show up|take effect|kick in|be visible|see (?:it|the change|the effect|your limits)|reach everyone)\b"#)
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
        guard !line.contains("?"),
              !match(#"\b(no|never|not|won't|can't|cannot|maybe|might|would|could|wish|rumor|hoping|cancelled|canceled|joke|fake|if)\b|\b(claude|gemini|passwords?|referral|giveaway|raffle|trial codes?|individual account)\b"#) else { return nil }
        // If the previous reset and the next one are in the same post, take
        // the clock and any "around" qualifier from the new promise only.
        let next = line.range(of:#"\btomorrow,? there(?:'s| is| will be) another (?:one|reset)\b.{0,90}?\blands? (?:by|at|around|before)\b"#,options:.regularExpression)
        let upcomingButton = line.range(of:#"\b(?:(?:something|button|switch) (?:will|is going to) be (?:pressed|pushed|clicked|flipped)|(?:i|we)(?:'ll| will) (?:press|push|click|flip) (?:the |a |that )?(?:big |red |magic |reset )*(?:button|switch))\b"#,options:.regularExpression)
        let planned = line.range(of:#"\b(?:global |usage |limit )?reset (?:will |is )?(?:lands?\b|landing\b|coming\b|tomorrow\b|today\b|in \d|by\b|at\b|around\b|before\b|scheduled\b|tonight\b)|\b(?:today|tomorrow|tonight),? we (?:will )?reset\b|\bwe(?:'ll| will) (?:be )?reset(?:ting)? (?:again|(?:codex |all |the |your |usage |rate |weekly )*limits?|everyone)|\breset(?:ting)? (?:everyone|all users)(?:'s)? .{0,32}(?:today|tomorrow|tonight|by |in \d)"#, options:.regularExpression)
        if match(#"\bbanked (?:usage |limit )?resets?\b"#) {
            guard match(#"\b(credit|grant|granting|provide|giving|everyone|all users|all paid|activated|online|deposited|rolling out|lands?|available)\b"#) else { return nil }
            kind = .banked
        } else if planned != nil {
            kind = .planned
        } else if let next,
                  line[..<next.lowerBound].suffix(125).range(of:#"\breset\b"#,options:.regularExpression) != nil {
            kind = .planned
        } else if match(#"\breset (?:has |is |was )?(?:landed|done|complete|completed|live|finished|propagated)\b|\b(?:we(?:'ve| have) reset (?:codex |all |the |your |usage |rate |weekly )*limits?|usage limits (?:have been|were) reset)\b"#) {
            kind = .landed
        } else if Self.rolloutHint(line,upcoming:upcomingButton != nil) {
            kind = .hint
        } else { return nil }
        self.id = id
        self.date = date
        quote = String(excerpt.prefix(480))
        // “was pressed”属于过去式。即使帖子刚发出，也不能按传播耗时再推一次重置。
        let event:Range<String.Index>?
        switch kind {
        case .planned: event = next ?? planned
        case .hint: event = upcomingButton
        case .landed, .banked: event = nil
        }
        forecast = event.flatMap { Self.statedForecast(line,event:$0,posted:date) }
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
                  let rows = root["tweets"] as? [[String:Any]] else { return nil }
            let context = root["radar_context"] as? [[String:Any]] ?? []
            var items = [ResetPost](), seen = Set<String>(), readable = false
            func ingest(_ row:[String:Any], contextOnly:Bool) {
                guard let id = row["id"] as? String, let link = row["url"] as? String,let at = row["at"] as? String,
                      !seen.contains(id),let date = Self.date(at), let text = row["text"] as? String else { return }
                readable = true
                guard let post = ResetPost(id:id,link:link,date:date,text:text) else { return }
                // The public context lane also contains chatter. Its presence alone
                // cannot establish a reset, a deadline, or a credit grant.
                if contextOnly || row["visibility_only"] as? Bool == true {
                    guard post.kind == .hint else { return }
                }
                if post.kind == .hint && row["is_reply"] as? Bool == true { return }
                seen.insert(id)
                items.append(post)
            }
            for row in rows.prefix(200) { ingest(row,contextOnly:false) }
            for row in context.prefix(100) { ingest(row,contextOnly:true) }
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
                    .replacingOccurrences(of:"&nbsp;",with:" ")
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

    /// A report of completion is silent, but still closes an earlier forecast
    /// for that Pacific day. Keep a separate forecast for a later day.
    static func select(_ bySource:[ResetSource:[ResetPost]], at now:Date) -> (post:ResetPost?, label:String?) {
        let posts = bySource.values.joined()
        let completed = posts.filter { $0.kind == .landed && $0.date <= now }.map(\.date).max()
        let selected = posts.filter { post in
            guard post.relevant(at:now) else { return false }
            if let completed, post.date <= completed, let target = post.target,
               ResetPost.pacific.isDate(completed,inSameDayAs:target) { return false }
            return true
        }.max { a,b in
            if a.date != b.date { return a.date < b.date }
            if (a.kind == .hint) != (b.kind == .hint) { return a.kind == .hint }
            return a.id < b.id
        }
        let sources = bySource.keys.filter { source in
            guard let selected else { return true }
            return bySource[source]?.contains { $0.id == selected.id && $0.kind == selected.kind } == true
        }
        let label = sources.map(\.name).sorted().joined(separator:" · ")
        return (selected,label.isEmpty ? nil : label)
    }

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
                    let active = self.candidates.filter { src,_ in
                        now.timeIntervalSince(self.last[src] ?? .distantPast) <= src.interval+120
                    }
                    let selection = Self.select(active,at:now)
                    self.changed?(selection.post,self.last.values.max(),selection.label)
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
