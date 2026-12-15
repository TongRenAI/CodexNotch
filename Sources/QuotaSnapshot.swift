import Foundation
import CryptoKit
import Darwin

/// One read, two independent values. An absent or malformed inventory is not zero cards.
struct ResetCard: Equatable {
    let key: String
    let expires: Date?
    func daysLeft(at now: Date) -> Int? {
        expires.map { max(0,Int(ceil($0.timeIntervalSince(now)/86400))) }
    }
}

struct QuotaSnapshot: Equatable {
    let scope: String?
    let checked: Date
    let weekly: Weekly?
    let cards: [ResetCard]?
    let shared: Bool

    static func digest(_ text: String) -> String {
        SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    static func decode(_ response:[String:Any], now:Date, shared:Bool = false) throws -> QuotaSnapshot {
        guard response["error"] == nil, let result = response["result"] as? [String:Any] else {
            throw QuotaError.unavailable
        }
        let rawScope = result["accountId"] as? String
        let scope = rawScope.flatMap { !$0.isEmpty ? (shared ? $0 : digest($0)) : nil }
        let cards = inventory(result["rateLimitResetCredits"], now:now, shared:shared)
        let weekly: Weekly?
        do { weekly = try Weekly.parse(response, now:now) }
        catch { if cards == nil { throw error }; weekly = nil }
        return QuotaSnapshot(scope:scope,checked:now,weekly:weekly,cards:cards,shared:shared)
    }
    private static func inventory(_ object:Any?, now:Date, shared:Bool) -> [ResetCard]? {
        guard let data = object as? [String:Any], let count = data["availableCount"] as? Int,
              (0...200).contains(count), let entries = data["credits"] as? [[String:Any]] else { return nil }
        var cards = [ResetCard](), seen = Set<String>()
        for entry in entries where entry["status"] as? String == "available" {
            guard entry["resetType"] as? String == "codexRateLimits", let key = entry["id"] as? String,
                  !key.isEmpty, key.utf8.count < 256, seen.insert(key).inserted else { return nil }
            var date:Date?
            if let expiry = entry["expiresAt"], !(expiry is NSNull) {
                guard let number = expiry as? NSNumber, number.doubleValue.isFinite,
                      number.doubleValue > 1_500_000_000, number.doubleValue < 4_102_444_800 else { return nil }
                date = Date(timeIntervalSince1970:number.doubleValue)
            }
            cards.append(ResetCard(key:shared ? key : digest(key),expires:date))
        }
        guard cards.count == count else { return nil }
        return cards.filter { ($0.expires ?? .distantFuture)>now }.sorted {
            ($0.expires ?? .distantFuture) < ($1.expires ?? .distantFuture)
        }
    }

    /// The existing threshold monitor writes an atomic projection. Accept it only
    /// after an independent read has identified this account. Never trust file mtime.
    static let sharedFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Codex Quota Monitor/notch-v1.json")
    static func cached(url:URL = sharedFile, scope:String, after:Date, now:Date) -> QuotaSnapshot? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var statbuf = stat()
        guard fstat(fd,&statbuf)==0,statbuf.st_uid == geteuid(),
              statbuf.st_mode & S_IFMT == S_IFREG,statbuf.st_mode & 0o077 == 0,
              (1...65536).contains(statbuf.st_size),
              let bytes = try? handle.read(upToCount:65536), bytes.count == statbuf.st_size,
              let root = try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              root["version"] as? Int == 1, let seconds = root["checkedAt"] as? TimeInterval else { return nil }
        let checked = Date(timeIntervalSince1970:seconds)
        guard checked > after, (0...155).contains(now.timeIntervalSince(checked)),
              let sample = try? decode(root,now:checked,shared:true), sample.scope == scope,
              let week = sample.weekly, week.valid(at:now), sample.cards != nil else { return nil }
        return sample
    }
}

enum NotchPage: Equatable {
    case folded, reminders, sessions
    var open: Bool { self != .folded }
    func toggling(_ target: NotchPage) -> NotchPage { self == target ? .folded : target }
}

struct CardAlert: Equatable {
    let id:String
    let fire:Date
    let expires:Date
    let days:Int
}
enum CardPlan {
    static let prefix = "notch.card.v1."
    static var zone:TimeZone { .autoupdatingCurrent }
    static func nextCheck(after now:Date) -> Date {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        return [10,14].compactMap {
            calendar.nextDate(after:now,matching:DateComponents(hour:$0,minute:10,second:0),
                              matchingPolicy:.nextTime)
        }.min() ?? now.addingTimeInterval(3600)
    }
    /// Each milestone has a stable identifier even across process restarts.
    /// If enabling late, issue the most urgent elapsed milestone only.
    static func alerts(scope:String, cards:[ResetCard], now:Date) -> [CardAlert] {
        var alerts = [CardAlert]()
        for card in cards {
            guard let expires = card.expires, expires > now else { continue }
            let key = QuotaSnapshot.digest(scope+"|"+card.key+"|"+String(Int(expires.timeIntervalSince1970)))
            for days in [7,3] {
                if days == 7 && expires.timeIntervalSince(now) <= 3*86400 { continue }
                alerts.append(CardAlert(id:prefix+key+".\(days)",fire:expires.addingTimeInterval(Double(-days*86400)),
                                        expires:expires,days:days))
            }
        }
        return alerts.sorted { $0.fire < $1.fire }
    }
}
