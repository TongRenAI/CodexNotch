import Foundation
import UserNotifications

// These module-local stand-ins are compiled into this test executable only.
// Requests and calendar triggers are the real Apple value objects, but the test
// cannot contact the notification daemon or change the user's preferences.
final class UserDefaults {
    static let standard = UserDefaults()
    private var values = [String:Any]()
    func bool(forKey key:String) -> Bool { values[key] as? Bool ?? false }
    func stringArray(forKey key:String) -> [String]? { values[key] as? [String] }
    func double(forKey key:String) -> Double { values[key] as? Double ?? 0 }
    func set(_ object:Any,forKey key:String) { values[key] = object }
}
protocol UNUserNotificationCenterDelegate: AnyObject {}
final class UNUserNotificationCenter {
    struct Settings { var authorizationStatus:UNAuthorizationStatus }
    static let fake = UNUserNotificationCenter()
    static func current() -> UNUserNotificationCenter { fake }
    weak var delegate:UNUserNotificationCenterDelegate?
    var allowed = false
    var asked = 0
    var settingsReads = 0
    var submissions = 0
    var pending = [String:UNNotificationRequest]()
    var immediate = [UNNotificationRequest]()
    func requestAuthorization(options:UNAuthorizationOptions, completionHandler:(Bool,Error?)->Void) {
        asked += 1
        completionHandler(allowed,nil)
    }
    func getNotificationSettings(completionHandler:(Settings)->Void) {
        settingsReads += 1
        completionHandler(Settings(authorizationStatus:allowed ? .authorized:.denied))
    }
    func getPendingNotificationRequests(completionHandler:([UNNotificationRequest])->Void) {
        completionHandler(Array(pending.values))
    }
    func removePendingNotificationRequests(withIdentifiers ids:[String]) {
        for id in ids { pending.removeValue(forKey:id) }
    }
    func add(_ request:UNNotificationRequest, withCompletionHandler reply:((Error?)->Void)?) {
        submissions += 1
        if request.trigger == nil { immediate.append(request) }
        else { pending[request.identifier] = request }
        reply?(nil)
    }
}

@main enum NotificationTests {
    static func main() {
        var checks = 0
        func expect(_ predicate:Bool, _ message:String) {
            precondition(predicate,message)
            checks += 1
        }
        func flush() { RunLoop.main.run(until:Date().addingTimeInterval(0.035)) }
        let service = NotchNotifications(), fake = UNUserNotificationCenter.fake
        var visibleNews = 0
        service.onFreshPost = { visibleNews += 1 }
        let now = Date()
        func snapshot(_ days:Double?, account:String = "mock-user") -> QuotaSnapshot {
            let entries = days.map { [ResetCard(key:"mock-key",expires:now.addingTimeInterval($0*86400))] } ?? []
            return QuotaSnapshot(scope:account,checked:now,weekly:nil,cards:entries,shared:false)
        }
        let data = snapshot(11)
        let posted = now.addingTimeInterval(-120)
        let millis = UInt64(posted.timeIntervalSince1970*1000)
        let postID = String((millis - 1288834974657)<<22)
        let post = ResetPost(id:postID,link:"https://x.com/thsottiaux/status/"+postID,
                             date:posted,text:"Global reset in 30 minutes.")!
        service.checkPermission { preconditionFailure("Should not ask for permission") }
        service.update(data,now:now)
        service.notify(post)
        flush()
        expect(!service.enabled(.cards) && !service.enabled(.news),"both start disabled")
        expect(fake.asked==0 && fake.settingsReads==0 && fake.submissions==0 && visibleNews==0,"no work while off")
        service.toggle(.cards) { expect(!$0,"denial leaves switch off") }
        flush()
        expect(fake.asked==1 && !service.enabled(.cards),"denial retained")
        fake.allowed = true
        service.toggle(.cards) { expect($0,"approved") }
        flush()
        expect(service.enabled(.cards) && !service.enabled(.news),"independent approvals")
        service.update(data,now:now)
        flush()
        expect(fake.pending.count==2 && fake.immediate.isEmpty,"two future requests")
        let plan = CardPlan.alerts(scope:data.scope!,cards:data.cards!,now:now)
        for item in plan {
            guard let req = fake.pending[item.id], let trigger = req.trigger as? UNCalendarNotificationTrigger,
                  let triggerDate = trigger.nextTriggerDate() else { preconditionFailure("missing trigger") }
            expect(!trigger.repeats && trigger.dateComponents.timeZone == CardPlan.zone,"current time zone for local notifications")
            expect(abs(triggerDate.timeIntervalSince(item.fire)) < 1,"actual fire time")
            expect(req.content.title.contains(tr("\(item.days) 天","\(item.days) days")),"day label")
        }
        service.update(data,now:now,force:true)
        flush()
        expect(fake.submissions==2,"same data does not resubmit")
        service.update(snapshot(11,account:"other"),now:now)
        flush()
        expect(fake.pending.count==2 && plan.allSatisfy { fake.pending[$0.id] == nil },"account switch replaces")
        service.update(snapshot(nil),now:now)
        flush()
        expect(fake.pending.isEmpty,"redeemed card cancels both")
        let urgent = snapshot(2)
        service.update(urgent,now:now)
        flush()
        expect(fake.immediate.count==1 && fake.immediate[0].content.title.contains(tr("3 天","3 days")),"late only sends most urgent")
        let restarted = NotchNotifications()
        restarted.update(urgent,now:now)
        flush()
        expect(fake.immediate.count==1,"restart deduplicates past alert")
        restarted.update(data,now:now)
        flush()
        expect(fake.pending.count==2,"restored future milestones")
        restarted.toggle(.news) { expect($0,"news authorized") }
        flush()
        restarted.onFreshPost = { visibleNews += 1 }
        restarted.notify(post)
        restarted.notify(post)
        flush()
        restarted.notify(post)
        flush()
        expect(fake.immediate.count==2,"two sources and repeated post coalesce")
        expect(visibleNews==1,"only one visual hint for the same public post")
        func newPost(_ offset:Int,_ body:String)->ResetPost {
            let id=String((millis+UInt64(offset*1000)-1288834974657)<<22)
            return ResetPost(id:id,link:"https://x.com/thsottiaux/status/"+id,
                             date:posted.addingTimeInterval(Double(offset)),text:body)!
        }
        let oldHint=newPost(1,"At 4pm PT, the button was pressed. Give it 10 minutes to propagate.")
        for report in [oldHint,newPost(2,"Reset completed."),newPost(3,"Banked reset is online."),newPost(4,"Reset in 1 minute.")] {
            restarted.notify(report)
        }
        flush()
        expect(fake.immediate.count==2 && visibleNews==1,"no banner or flash for a past action, completion, credit or expired plan")
        let hint=newPost(5,"At 4pm PT tomorrow, the button will be pressed. Give it 10 minutes to propagate.")
        restarted.notify(hint)
        restarted.notify(hint)
        flush()
        let again=NotchNotifications()
        again.onFreshPost = { visibleNews += 1 }
        again.notify(hint)
        flush()
        expect(fake.immediate.count==3 && visibleNews==2,"one hint across retries, restart and multiple sources")
        let alert=fake.immediate[2].content
        expect(alert.title.contains(tr("可能重置","Possible reset")) &&
               alert.body.contains(tr("尚未确认","unconfirmed")),"banner labels uncertainty")
        expect(!alert.body.contains("4pm") && !alert.body.contains(hint.quote),"no guessed deadline or raw post in banner")
        let later=newPost(6,"Reset completed.")
        again.notify(later)
        flush()
        expect(fake.immediate.count==3 && visibleNews==2,"no second alert on completion")
        again.notify(newPost(7,"Reset lands in 2 hours."))
        again.notify(oldHint)
        flush()
        expect(fake.immediate.count==4 && visibleNews==3,"distinct future forecast still alerts after silent history")
        restarted.toggle(.cards) { expect(!$0,"disabled") }
        flush()
        expect(fake.pending.isEmpty && restarted.enabled(.news),"turn off card alone")
        fake.allowed = false
        var revoked = false
        restarted.checkPermission { revoked = true }
        flush()
        expect(revoked && !restarted.enabled(.news),"macOS revocation respected")
        print("PASS \(checks) simulated notification checks · real calendar triggers · no OS requests")
    }
}
