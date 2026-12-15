import Foundation

@main
struct ReminderTests {
    static var count = 0
    static func expect(_ value:Bool,_ note:String) {
        precondition(value,note)
        count += 1
    }
    static func main() throws {
        typealias Object = [String:Any]
        let now = Date(timeIntervalSince1970:1797300000)
        let exp = Date(timeIntervalSince1970:1799110800)
        let card:Object = ["id":"example-credit","resetType":"codexRateLimits","expiresAt":1799110800,"status":"available"]
        let week:Object = ["windowDurationMins":10080,"resetsAt":1798100000,"usedPercent":23]
        func sample(_ entries:[Object]?,_ count:Int=1,weekly:Bool=true) throws -> QuotaSnapshot {
            var result:Object = ["accountId":"example-account"]
            if weekly { result["rateLimits"] = ["secondary":week] }
            if let entries { result["rateLimitResetCredits"] = ["availableCount": count,"credits":entries] as Object }
            return try QuotaSnapshot.decode(["result":result],now:now)
        }
        let data = try sample([card])
        let scope = data.scope!, cards = data.cards!
        expect(data.weekly?.remaining==77 && cards.count==1,"week with banked card")
        expect(cards[0].expires==exp && cards[0].key != "example-credit","expiry and hashed key")
        expect(try sample(nil).cards==nil,"absent inventory is unknown")
        expect(try sample([],0).cards==[],"reported empty")
        expect(try sample([card],weekly:false).cards==cards,"card with no weekly bucket")
        expect(try sample([card,card],2).cards==nil,"duplicate credit")
        expect(try sample([card],2).cards==nil,"partial account detail")
        var other = card
        other["status"] = "used"
        expect(try sample([other],0).cards==[],"used card ignored")
        other = card
        other["expiresAt"] = 1797000000
        expect(try sample([other]).cards==[],"expired ignored")
        other["expiresAt"] = NSNull()
        expect(try sample([other]).cards?.first?.expires==nil,"missing expiry not invented")
        other["expiresAt"] = 1799110800000
        expect(try sample([other]).cards==nil,"out-of-range dates")
        other["id"] = "second"
        other["expiresAt"] = 1798050000
        let sorted = try sample([card,other],2)
        expect(sorted.cards?.first?.key==QuotaSnapshot.digest("second"),"soonest first")
        let all = CardPlan.alerts(scope:scope,cards:cards,now:now)
        expect(all.count==2 && all[0].days==7 && all[1].days==3,"milestones")
        expect(all[0].fire.timeIntervalSince1970==1798506000 && all[1].fire.timeIntervalSince1970==1798851600,"7 and 3 days")
        expect(all[0].id != all[1].id && all==CardPlan.alerts(scope:scope,cards:cards,now:now.addingTimeInterval(120)),"stable deduplication")
        expect(all != CardPlan.alerts(scope:"different",cards:cards,now:now),"account isolation")
        expect(CardPlan.alerts(scope:scope,cards:cards,now:exp.addingTimeInterval(-86400)).map(\.days)==[3],"late start retains only urgent milestone")
        expect(CardPlan.alerts(scope:scope,cards:cards,now:exp).isEmpty,"expiry")
        expect(CardPlan.alerts(scope:scope,cards:[],now:now).isEmpty,"consumed")
        expect(CardPlan.alerts(scope:scope,cards:sorted.cards!,now:now).count==4,"two cards")
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier:"en_US_POSIX")
        fmt.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        expect(fmt.string(from:all[0].fire)=="2026-12-29 09:00:00","Beijing seven days")
        expect(fmt.string(from:all[1].fire)=="2027-01-02 09:00:00","Beijing three days")
        fmt.timeZone = CardPlan.zone
        for (date,target) in [("2026-12-15 10:09:59","2026-12-15 10:10:00"),
                              ("2026-12-15 10:10:00","2026-12-15 14:10:00"),
                              ("2026-12-15 14:10:00","2026-12-16 10:10:00")] {
            expect(fmt.string(from:CardPlan.nextCheck(after:fmt.date(from:date)!))==target,"daily check")
        }
        let file = URL(fileURLWithPath:CommandLine.arguments[1])
        let value = QuotaSnapshot.cached(url:file,scope:scope,after:.distantPast,now:now)
        expect(value?.weekly?.remaining==77 && value?.cards==cards && value?.shared==true,"Python to Swift")
        expect(QuotaSnapshot.cached(url:file,scope:scope,after:now,now:now)==nil,"never replace a newer read")
        expect(QuotaSnapshot.cached(url:file,scope:scope,after:.distantPast,now:now.addingTimeInterval(146))==nil,"stale")
        expect(QuotaSnapshot.cached(url:file,scope:scope,after:.distantPast,now:now.addingTimeInterval(-20))==nil,"clock drift")
        expect(QuotaSnapshot.cached(url:file,scope:"invalid",after:.distantPast,now:now)==nil,"mismatched account")
        let link = file.deletingLastPathComponent().appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
        expect(QuotaSnapshot.cached(url:link,scope:scope,after:.distantPast,now:now)==nil,"skip symlink")
        let loose = file.deletingLastPathComponent().appendingPathComponent("loose")
        try FileManager.default.copyItem(at:file,to:loose)
        try FileManager.default.setAttributes([.posixPermissions:0o644],ofItemAtPath:loose.path)
        expect(QuotaSnapshot.cached(url:loose,scope:scope,after:.distantPast,now:now)==nil,"skip shared file")
        expect(CompletionEffect.restored(nil) == .fireworks && CompletionEffect.restored("future") == .fireworks,"preserve default")
        expect(CompletionEffect.restored("orbit") == .orbit && CompletionEffect.restored("aurora") == .aurora,"restore")
        expect(CompletionEffect.scenes.count==11 && !CompletionEffect.scenes.contains(.random),"eleven concrete scenes")
        expect(CompletionEffect.restored("random") == .random,"keep selected random mode")
        var deck = EffectDeck()
        var last = deck.take(.sword)
        var validShuffle = true
        for _ in 0..<500 {
            var pass = Set<CompletionEffect>()
            for _ in CompletionEffect.scenes {
                let next = deck.take(.random)
                if last == next { validShuffle = false }
                last = next
                pass.insert(next)
            }
            if pass != Set(CompletionEffect.scenes) { validShuffle = false }
        }
        expect(validShuffle && deck.take(.blossom) == .blossom,"shuffle bag is balanced across cycles without adjacent repeats")
        var catalog = EffectLibrary()
        catalog.hide(.blossom)
        catalog.hide(.lycoris)
        expect(catalog.visible.count==9 && !catalog.visible.contains(.blossom),"hide two styles")
        expect(EffectLibrary(hidden:catalog.encoded).visible==catalog.visible,"restore hidden preference")
        let active=Set((0..<9).map{ _ in deck.take(.random,from:catalog) })
        expect(active==Set(catalog.visible),"random excludes removed")
        catalog.restore(.blossom)
        expect(catalog.available(.blossom) == .blossom && catalog.available(.lycoris) == .fireworks,"restore style")
        for scene in CompletionEffect.scenes {catalog.hide(scene)}
        expect(catalog.visible.count==1 && deck.take(.random,from:catalog)==catalog.visible.first,"always one remaining")
        expect(EffectLibrary(hidden:CompletionEffect.scenes.map(\.rawValue)).visible.count==11,"invalid preferences recovered")
        var u = Session(id:"sample",name:"fixture",project:"demo",started:now,updated:now,
                        status:.completed,readMarker:.unread)
        var signals = IndicatorSignals()
        func idle(_ seconds:Double,_ looking:Bool=false,_ available:Bool=true) -> Bool {
            signals.unread(.ready([u]),available:available,looking:looking,now:now.addingTimeInterval(seconds))
        }
        expect(!idle(0) && !idle(1799),"stay still for first half hour")
        expect(idle(1800) && !idle(1801) && !idle(7200),"one hint for a continuous unread period")
        u.readMarker = .read
        expect(!idle(7201),"all read is still")
        u.readMarker = .unread
        expect(idle(7202) && !idle(7300,true) && !idle(10800),"new arrival once, Recent suppresses follow-up without marking read")
        u.hostID = "remote"
        u.status = .running
        expect(idle(11000) && !idle(12799) && idle(12800) && !idle(15000),"different host, arrival and one reminder even while running")
        u.status = .completed
        expect(!idle(15001) && !idle(16801,false,false) && !idle(16802),"same unread after task end and temporary outage")
        var mail=IndicatorSignals()
        let alt=Session(id:"other",name:"second",project:"demo",started:now,updated:now,status:.completed,readMarker:.unread)
        var local=u
        local.hostID=nil
        let runningRow=Session(id:"active",name:"active",project:"demo",started:now,updated:now)
        func wave(_ list:[Session],_ t:Double,_ available:Bool=true)->Bool {
            mail.unread(.ready(list),available:available,looking:false,now:now.addingTimeInterval(t))
        }
        expect(!wave([runningRow],0) && wave([runningRow,local,u],1),"coalesced simultaneous arrivals with other active tasks")
        expect(!wave([u,local,runningRow],2) && !wave([u,runningRow],3),"order changes and partial reads")
        expect(wave([u,alt],30) && !wave([u,alt],31),"new unread at constant count")
        expect(!wave([],32,false) && !wave([alt,u],40),"unavailable state never re-arms")
        expect(!wave([alt,u],1800.99) && wave([alt,u],1801) && !wave([alt,u],1802),"first independent reminder")
        expect(!wave([alt,u],1830,false) && wave([alt,u],1831),"second overdue reminder on next valid poll")
        expect(!wave([alt],4000) && !wave([],4001) && wave([alt],4002),"per-thread rearm only after clearing")
        expect(!wave([alt],4003) && !wave([alt],4004),"newly surviving list remains steady")
        expect(!IndicatorTiming.lightCycle.isZero && IndicatorTiming.lightCycle==3 && IndicatorTiming.wavePeriod<1,"three-second cycle and short wave")
        expect(1-IndicatorTiming.strength > 0.4 && IndicatorTiming.count == 3,"legible low point")
        func observe(_ keys:[String],_ days:Double,_ who:String="A")->QuotaCue? {
            let values = keys.map { ResetCard(key:$0,expires:now.addingTimeInterval(86400*days)) }
            return signals.cards(QuotaSnapshot(scope:who,checked:now,weekly:nil,cards:values,shared:false),now:now)
        }
        expect(observe(["a"],8)==nil && observe(["a"],7) == .sevenDays && observe(["a"],5)==nil,"7-day transition once")
        expect(observe(["a"],3) == .threeDays && observe(["a"],2.5)==nil && observe([],0)==nil,"3-day transition once, removal silent")
        expect(observe(["b"],15) == .cardAdded && observe(["b"],15)==nil,"new card without polling duplicates")
        expect(observe(["b","c"],2,"B")==nil,"new account gets a baseline")
        expect(observe([],0,"B")==nil,"using or losing a card stays quiet")
        let several = [ResetCard(key:"new",expires:nil),ResetCard(key:"near",expires:now.addingTimeInterval(6*86400)),
                       ResetCard(key:"urgent",expires:now.addingTimeInterval(2*86400))]
        let multiCardSample = QuotaSnapshot(scope:"B",checked:now,weekly:nil,cards:several,shared:false)
        expect(signals.cards(multiCardSample,now:now) == .threeDays,"one alert, most urgent first")
        expect(signals.cards(multiCardSample,now:now)==nil && signals.cards(nil,now:now)==nil,"silent identical and missing observations")
        expect(observe(["short"],5,"B") == .sevenDays,"new card in the last week carries its deadline")
        expect(observe(["gone"],-1,"B")==nil && observe(["gone"],0,"B")==nil,"expired cards never flash")
        let sourceID = "2131494304573215049"
        let linkBase = "https://x.com/thsottiaux/status/"+sourceID
        let posted = ISO8601DateFormatter().date(from:"2026-12-11T21:00:18Z")!
        func kind(_ text:String, url:String?=nil) -> ResetPost.Kind? {
            ResetPost(id:sourceID,link:url ?? linkBase,date:posted,text:text)?.kind
        }
        expect(kind("Reset lands by 8pm PST. Enjoy.") == .planned,"forecast")
        expect(kind("Global reset tomorrow around 4pm PST.") == .planned,"global")
        expect(kind("All done. Tomorrow, we reset again.") == .planned,"next reset despite completion")
        expect(kind("My dot just confirmed that the reset is done") == .landed,"completion")
        expect(kind("Happy GPT day. Reset landed.") == .landed,"completion terse")
        expect(kind("Banked reset is online.") == .banked,"banked")
        for noise in ["no reset tomorrow","Reset tomorrow?","Thinking of doing a reset","reset probability 90%","we will reset passwords","Claude reset tomorrow","will select randomly from DMs","cancelled global reset tomorrow","reset your usage to test","3X usage in all plans"] {
            expect(kind(noise)==nil,"reject "+noise)
        }
        expect(kind("Reset landed.",url:"https://invalid.example/test")==nil,"invalid link")
        expect(ResetPost(id:sourceID,link:linkBase,date:now,text:"Reset landed.")==nil,"recycled post")
        let tweet = ["url":linkBase,"at":"2026-12-11T21:00:18.000Z","id":sourceID,"text":"Reset lands by 8pm PST."]
        var payload:Object = ["version":1,"stale":false,"profile":["handle":"thsottiaux"],"fetched_at":tweet["at"]!,"tweets":[tweet]]
        func feed(_ now:Date) throws -> [ResetPost]? {
            ResetSource.feed.posts(in:try JSONSerialization.data(withJSONObject:payload),now:now)
        }
        let fresh = try feed(posted)
        expect(fresh?.count==1 && fresh?.first?.kind == .planned,"feed")
        let post=fresh![0]
        var receipts=NewsReceipts(ids:["bad",""])
        expect(receipts.ids.isEmpty && !receipts.hasRead(post),"start unread without persisted text")
        let otherID=String(UInt64(post.id)!+1)
        let follow=ResetPost(id:otherID,link:"https://x.com/thsottiaux/status/"+otherID,date:posted,text:"Reset done.")!
        func view(_ post:ResetPost?,_ t:Double,_ visible:Bool=true)->Bool {
            receipts.observe(post,displayed:visible,now:posted.addingTimeInterval(t))
        }
        expect(!view(post,0) && !view(post,0.75) && !view(post,0.8,false),"short peek does not mark read")
        expect(!view(post,2) && !view(follow,2.99) && !view(follow,3.98),"post replacement restarts dwell")
        expect(view(follow,4) && receipts.hasRead(follow) && !receipts.hasRead(post),"independent seen post")
        expect(!view(follow,5) && !view(post,6) && !view(nil,6.99) && !view(post,8),"source gap interrupts visibility")
        expect(view(post,9) && !view(post,10),"dwell completes once")
        let restored=NewsReceipts(ids:receipts.ids)
        expect(restored.hasRead(post) && restored.hasRead(follow) && restored.ids.count==2,"restart preserves only IDs")
        var visited=NewsReceipts()
        expect(visited.markRead(post,now:posted) && !visited.markRead(post,now:posted),"successful source open acknowledges immediately and once")
        expect(!visited.markRead(follow,now:now),"expired post cannot consume marker")
        let target = fresh![0].target!
        expect(fmt.string(from:target)=="2026-12-12 12:00:00","8 pm PST in December mapped to Beijing")
        expect(!fresh![0].relevant(at:target.addingTimeInterval(1)),"do not advertise expired window")
        let pacific = ResetPost(id:sourceID,link:linkBase,date:posted,text:"Global reset tomorrow around 4pm PT.")!
        fmt.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        expect(fmt.string(from:pacific.target!)=="2026-12-13 08:00:00" && pacific.approximate,"tomorrow in the speaker's timezone")
        expect(ResetPost(id:sourceID,link:linkBase,date:posted,text:"Tomorrow, we reset again. By EOD.")?.target==nil,"no invented time")
        expect(fresh![0].relevant(at:posted) && !fresh![0].relevant(at:now),"filter old signals")
        expect(try feed(now)==nil,"reject delayed cache")
        payload["stale"] = true
        expect(try feed(posted)==nil,"reject explicit stale")
        let html = """
        TIBO UPDATES <li data-tibo-post-id="\(sourceID)">
        <a href="\(linkBase)">source</a><time datetime="2026-12-11T21:00:18+00:00"></time>
        <p class="reset-tibo-post-original" lang="en"><b>英文原文</b>Reset lands by 8pm PST.</p></li>
        """
        let radar = ResetSource.radar.posts(in:Data(html.utf8),now:posted)
        expect(radar==fresh && restored.hasRead(radar![0]),"same post on different aggregators stays read")
        expect(ResetSource.radar.posts(in:Data("<html></html>".utf8),now:now)==nil,"layout failed")
        if CommandLine.arguments.count>3 {
            let json = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))
            let page = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3]))
            let source = try JSONSerialization.jsonObject(with:json) as! Object
            let iso = ISO8601DateFormatter()
            iso.formatOptions.insert(.withFractionalSeconds)
            let fetched = iso.date(from:source["fetched_at"] as! String)!
            let readings = [ResetSource.feed.posts(in:json,now:fetched),ResetSource.radar.posts(in:page,now:fetched)]
            for reading in readings {
                expect(reading?.contains(where: { $0.id == sourceID && $0.kind == .planned })==true,"archived preview")
                expect(reading?.contains(where: { $0.id == "2131602423676641488" && $0.kind == .landed })==true,"archived confirmation")
                print("Parsed source: \(reading!.count) recognized, \(reading!.filter{$0.relevant(at:fetched)}.count) current")
            }
        }
        print("PASS \(count) reminder, account, handoff, scene and public source checks")
    }
}
