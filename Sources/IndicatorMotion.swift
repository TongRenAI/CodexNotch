import Foundation

/// Local presentation only. A skipped async question may have no dismissal
/// event, even though delivery succeeded. Never resolve a request in Codex.
struct QuestionReminders {
    private static let storageKey = "ignoredQuestionDigests.v1"
    private static let limit = 256
    private let defaults:UserDefaults?
    private var ignored:[String]

    init(defaults:UserDefaults? = nil) {
        self.defaults=defaults
        let saved=defaults?.stringArray(forKey:Self.storageKey) ?? []
        ignored=Array(saved.suffix(Self.limit).filter{$0.utf8.count==64})
    }

    private func digest(_ session:String,_ request:WaitRequest)->String {
        QuotaSnapshot.digest("async-question\0"+session+"\0"+request.id)
    }

    /// Apply on the main thread after each read, including reads that were
    /// already in flight during a click. Keep the raw event cursor untouched.
    func display(_ rows:[Session])->Activity {
        guard !ignored.isEmpty else {return .ready(rows)}
        var visible=rows
        for i in rows.indices where rows[i].isRunning && !rows[i].pending.isEmpty {
            let row=rows[i]
            for request in row.pending where request.canIgnore && ignored.contains(digest(row.key,request)) {
                visible[i].ignoredQuestions.append(request)
            }
            if !visible[i].ignoredQuestions.isEmpty {
                let muted=visible[i].ignoredQuestions
                visible[i].pending.removeAll {muted.contains($0)}
            }
        }
        return .ready(visible)
    }

    /// Check again at activation. A reply, a different turn, or a second
    /// press on the old menu must never dismiss a replacement question.
    mutating func perform(_ choice:QuestionChoice,on activity:inout Activity)->Bool {
        guard case .ready(var rows)=activity,
              let i=rows.firstIndex(where:{$0.key==choice.session}),
              rows[i].questionChoices.contains(choice) else {return false}
        let key=digest(choice.session,choice.request)
        if choice.ignored {
            ignored.removeAll{$0==key}
            rows[i].ignoredQuestions.removeAll{$0==choice.request}
            rows[i].pending.append(choice.request)
        } else {
            ignored.append(key)
            if ignored.count>Self.limit {ignored.removeFirst()}
            rows[i].pending.removeAll{$0==choice.request}
            rows[i].ignoredQuestions.append(choice.request)
        }
        if ignored.isEmpty {defaults?.removeObject(forKey:Self.storageKey)}
        else {defaults?.set(ignored,forKey:Self.storageKey)}
        activity = .ready(rows)
        return true
    }
}

/// Numbers, activity arc and both message indicators have independent clocks.
enum IndicatorTiming {
    static let cycle:TimeInterval = 3.6
    static let turn:TimeInterval = 1.8
    static let pulse:TimeInterval = 1.08
    static let count = 3
    static let strength = 0.57
    static let unreadDelay:TimeInterval = 30*60
    static let lightCycle:TimeInterval = 3
    static let wavePeriod:TimeInterval = 0.84
    static let lightFade:TimeInterval = 0.30
    static let inputDelay:TimeInterval = 5*60
    static let inputCycle:TimeInterval = 4.8
    static let inputPulse:TimeInterval = 0.44
}

/// Momentary quota events. When several cards cross a boundary together,
/// prefer the shortest remaining validity and play just one series of pulses.
enum QuotaCue: Int {
    case cardAdded = 0, sevenDays = 1, threeDays = 2, news = 3

    var caption:String {
        switch self {
        case .cardAdded: return tr("新增可用重置卡","New reset credit")
        case .sevenDays: return tr("重置卡将在 7 天内到期","A reset credit expires within 7 days")
        case .threeDays: return tr("重置卡将在 3 天内到期","A reset credit expires within 3 days")
        case .news: return tr("有新的公开重置消息","New public reset news")
        }
    }
}

/// Visual hints are local to this running instance. Never reads messages or
/// changes the desktop unread markers. Use independent clocks for each side.
struct IndicatorSignals {
    private struct Unread {
        var first:Date
        var acknowledged:Bool
    }
    private var previousUnread:[String:Unread]?
    private struct WaitKey:Hashable {
        let session:String
        let request:String
    }
    private struct Prompt {
        let began:Date
        var repeated:Bool
    }
    private var prompts = [WaitKey:Prompt]()
    private var previousCards:[String:Int]?
    private var cardScope:String?

    /// Browsing a list is not a reply. Coalesce simultaneous changes, keep
    /// timers for other sessions, and do not re-arm on a failed database read.
    mutating func needsInput(_ activity:Activity,now:Date)->Bool {
        guard case .ready(let sessions)=activity else {return false}
        var next=[WaitKey:Prompt]()
        var pulse=false
        for session in sessions where session.needsUser {
            for item in session.pending {
                let key=WaitKey(session:session.key,request:item.id)
                if var prompt=prompts[key] {
                    if !prompt.repeated && now.timeIntervalSince(prompt.began)>=IndicatorTiming.inputDelay {
                        pulse=true
                        prompt.repeated=true
                    }
                    next[key]=prompt
                } else {
                    let since=min(now,item.since ?? now)
                    // One reminder suffices if the app starts with an overdue request.
                    next[key]=Prompt(began:since,repeated:now.timeIntervalSince(since)>=IndicatorTiming.inputDelay)
                    pulse=true
                }
            }
        }
        prompts=next
        return pulse
    }

    /// Sidebar changes, not the running count, drive the lamp. Opening Recent
    /// acknowledges the delayed visual hint only. Never mark a conversation read.
    mutating func unread(_ activity:Activity, available:Bool, looking:Bool, now:Date) -> Bool {
        guard available, case .ready(let rows) = activity else {return false}
        let ids=Set(rows.lazy.filter(\.isUnread).map(\.key))
        var next=[String:Unread]()
        var ripple=false
        for id in ids {
            if var item=previousUnread?[id] {
                if looking {item.acknowledged=true}
                if item.first>now {item.first=now}
                if !item.acknowledged && now.timeIntervalSince(item.first)>=IndicatorTiming.unreadDelay {
                    item.acknowledged=true
                    ripple=true
                }
                next[id]=item
            } else {
                // Existing unread threads at launch get the light, no arrival wave.
                if previousUnread != nil {ripple=true}
                next[id]=Unread(first:now,acknowledged:looking)
            }
        }
        previousUnread=next
        return ripple
    }

    /// First load and account replacement are baselines. A new card or a
    /// transition through 7 or 3 days produces one hint, never a polling loop.
    mutating func cards(_ sample:QuotaSnapshot?, now:Date) -> QuotaCue? {
        guard let sample, let scope = sample.scope, let cards = sample.cards,
              (0...1800).contains(now.timeIntervalSince(sample.checked)) else { return nil }
        var levels = [String:Int]()
        for card in cards {
            if let expiry = card.expires, expiry<=now { continue }
            let remaining = card.expires?.timeIntervalSince(now) ?? .infinity
            levels[card.key] = remaining <= 3*86400 ? 2 : (remaining <= 7*86400 ? 1:0)
        }
        defer { previousCards = levels; cardScope = scope }
        guard cardScope == scope, let old = previousCards else { return nil }
        let highest = levels.compactMap { key,level in
            level > (old[key] ?? -1) ? level : nil
        }.max()
        return highest.flatMap(QuotaCue.init(rawValue:))
    }
}
