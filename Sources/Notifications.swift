import Foundation
import UserNotifications

/// Mac-local notifications, independently opt-in. The 10% reminders belong to
/// the original LaunchAgent and never pass through this class.
final class NotchNotifications: NSObject, UNUserNotificationCenterDelegate {
    enum Channel: String { case cards, news }
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private var revision = 0
    private var requesting = false
    private var lastPlan: [CardAlert]?
    private var retryAfter = Date.distantPast
    private let sentKey = "v17.card.scheduled"
    private let newsKey = "v17.posts.sent"
    private let latestKey = "v17.posts.lastTimestamp"
    private var deliveredNews = Set<String>()
    var onOpen: (() -> Void)?
    var onFreshPost: (() -> Void)?
    var onError: ((String) -> Void)?
    override init() {
        super.init()
        center.delegate = self
    }
    func enabled(_ channel:Channel) -> Bool { defaults.bool(forKey:"v17.enable."+channel.rawValue) }
    func toggle(_ channel:Channel, completion:@escaping (Bool)->Void) {
        guard !requesting else { return }
        let key = "v17.enable."+channel.rawValue
        if enabled(channel) {
            defaults.set(false,forKey:key)
            if channel == .cards { clearCards() }
            completion(false)
            return
        }
        requesting = true
        center.requestAuthorization(options:[.alert,.sound]) { [weak self] ok, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.requesting = false
                self.defaults.set(ok,forKey:key)
                if !ok { self.onError?(tr("请在系统设置中允许通知","Allow notifications in System Settings")) }
                completion(ok)
            }
        }
    }

    func checkPermission(_ done:@escaping ()->Void) {
        guard enabled(.cards) || enabled(.news) else { return }
        center.getNotificationSettings { [weak self] settings in
            guard settings.authorizationStatus == .denied else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                for channel in [Channel.cards,.news] { self.defaults.set(false,forKey:"v17.enable."+channel.rawValue) }
                self.clearCards()
                self.onError?(tr("系统已关闭通知","Notifications are off"))
                done()
            }
        }
    }

    func clearCards() { reconcile([],force:true) }
    func update(_ snapshot:QuotaSnapshot, now:Date, force:Bool = false) {
        guard enabled(.cards), let scope = snapshot.scope, let cards = snapshot.cards,
              (0...180).contains(now.timeIntervalSince(snapshot.checked)) else { return }
        let planned = CardPlan.alerts(scope:scope,cards:cards,now:now)
        reconcile(Array(planned.prefix(48)),force:force)
    }
    private func reconcile(_ plan:[CardAlert], force:Bool) {
        if !force && (plan == lastPlan || Date() < retryAfter) { return }
        revision += 1
        let serial = revision
        lastPlan = plan
        let wanted = Set(plan.map(\.id))
        center.getPendingNotificationRequests { [weak self] requests in
            DispatchQueue.main.async {
                guard let self, self.revision == serial else { return }
                let existing = Set(requests.map(\.identifier).filter { $0.hasPrefix(CardPlan.prefix) })
                let obsolete = existing.subtracting(wanted)
                if !obsolete.isEmpty { self.center.removePendingNotificationRequests(withIdentifiers:Array(obsolete)) }
                // An already queued date in the past should not become a new alert on restart.
                var saved = Set(self.defaults.stringArray(forKey:self.sentKey) ?? [])
                saved.formIntersection(wanted)
                self.defaults.set(Array(saved),forKey:self.sentKey)
                guard self.enabled(.cards) else { return }
                for event in plan where !existing.contains(event.id) {
                    let now = Date()
                    guard event.expires > now, !(event.fire <= now && saved.contains(event.id)) else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = tr("Codex 重置卡将在 \(event.days) 天内到期","Codex reset credit expires within \(event.days) days")
                    content.body = tr("当地时间 \(Self.stamp.string(from:event.expires)) 到期。请在用量页面确认是否仍可使用。","Expires \(Self.stamp.string(from:event.expires)) local time. Check availability in usage settings.")
                    content.sound = .default
                    var calendar = Calendar(identifier:.gregorian)
                    calendar.timeZone = CardPlan.zone
                    let parts = calendar.dateComponents([.year,.month,.day,.hour,.minute,.second,.timeZone],from:event.fire)
                    let trigger = event.fire > now ? UNCalendarNotificationTrigger(dateMatching:parts,repeats:false) : nil
                    let request = UNNotificationRequest(identifier:event.id,content:content,trigger:trigger)
                    self.center.add(request) { [weak self] error in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            if self.lastPlan?.contains(where: { $0.id == event.id }) != true {
                                self.center.removePendingNotificationRequests(withIdentifiers:[event.id])
                                return
                            }
                            if error != nil {
                                self.lastPlan = nil
                                self.retryAfter = Date().addingTimeInterval(120)
                                self.onError?(tr("未能设置到期提醒","Couldn’t schedule the reminder"))
                                return
                            }
                            var ids = Set(self.defaults.stringArray(forKey:self.sentKey) ?? [])
                            ids.insert(event.id)
                            self.defaults.set(Array(ids),forKey:self.sentKey)
                        }
                    }
                }
            }
        }
    }

    func notify(_ post:ResetPost) {
        let sent = defaults.stringArray(forKey:newsKey) ?? []
        guard enabled(.news), post.relevant(at:Date()), !sent.contains(post.id), !deliveredNews.contains(post.id),
              post.date.timeIntervalSince1970 > defaults.double(forKey:latestKey) else { return }
        deliveredNews.insert(post.id)
        onFreshPost?()
        let content = UNMutableNotificationContent()
        content.title = "Codex · "+post.kind.label
        if let target = post.target {
            let time=Self.stamp.string(from:target)
            let whenText = post.approximate ? tr("\(time) 左右","around \(time)") : tr("\(time) 前","by \(time)")
            content.body = tr("预计当地时间\(whenText)，以原帖及个人用量为准。","Expected \(whenText) local time. Check the source and your usage to confirm.")
        } else {
            content.body = tr("原帖时间 \(Self.stamp.string(from:post.date))（当地时间）。查看原文确认时间与适用套餐，到账以个人用量为准。","Posted at \(Self.stamp.string(from:post.date)) local time. See the post for timing and eligible plans. Check your own usage to confirm.")
        }
        content.sound = .default
        center.add(UNNotificationRequest(identifier:"notch.post."+post.id,content:content,trigger:nil)) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.deliveredNews.remove(post.id)
                if error != nil { self.onError?(tr("预告通知发送失败","Couldn’t send the reset alert")); return }
                let list = (self.defaults.stringArray(forKey:self.newsKey) ?? [])+[post.id]
                self.defaults.set(Array(list.suffix(64)),forKey:self.newsKey)
                self.defaults.set(max(self.defaults.double(forKey:self.latestKey),post.date.timeIntervalSince1970),forKey:self.latestKey)
            }
        }
    }
    private static let stamp:DateFormatter = {
        let f = DateFormatter()
        f.locale = Language.locale
        f.timeZone = CardPlan.zone
        f.dateFormat = Language.datePattern
        return f
    }()
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,
                                withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        completionHandler([.banner,.list,.sound])
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,
                                withCompletionHandler completionHandler:@escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { self?.onOpen?() }
            completionHandler()
        }
    }
}
