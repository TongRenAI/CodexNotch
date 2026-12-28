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
        let follow=ResetPost(id:otherID,link:"https://x.com/thsottiaux/status/"+otherID,date:posted,text:"Reset lands at 9pm PST.")!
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
        fmt.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        expect(fmt.string(from:target)=="2026-12-12 12:00:00","8 pm PST in December mapped to Beijing")
        expect(post.relevant(at:target.addingTimeInterval(-1)) && !post.relevant(at:target) &&
               !post.relevant(at:target.addingTimeInterval(1)),"withdraw at the exact instant, without a grace period")
        let pacific = ResetPost(id:sourceID,link:linkBase,date:posted,text:"Global reset tomorrow around 4pm PT.")!
        expect(fmt.string(from:pacific.target!)=="2026-12-13 08:00:00" && pacific.approximate,"tomorrow in the speaker's timezone")
        expect(!pacific.relevant(at:pacific.target!) && !pacific.relevant(at:pacific.target!.addingTimeInterval(3599)),
               "around is not an extra hour")
        func forecast(_ line:String) -> ResetPost {
            ResetPost(id:sourceID,link:linkBase,date:posted,text:line)!
        }
        let untimed = forecast("Tomorrow, we reset again. By EOD.")
        let midnight = ISO8601DateFormatter().date(from:"2026-12-12T08:00:00Z")!
        expect(untimed.target==nil && untimed.relevant(at:midnight.addingTimeInterval(-1)) &&
               !untimed.relevant(at:midnight),"tomorrow without a time never invents a deadline")
        expect(untimed.timing(fmt) == "美西 12月12日，时间待定","use a dated Pacific label without a fabricated clock")
        expect(forecast("Reset lands tomorrow. Lands by 4pm PST.").target == pacific.target,
               "keep an explicit follow-up clock with tomorrow's schedule")
        expect(forecast("Reset landed around 9am PST. Reset lands tomorrow by 4pm PST.").target == pacific.target,
               "the next standalone promise has its own date and clock")
        expect(forecast("Reset lands at 4pm PST today.").target == ISO8601DateFormatter().date(from:"2026-12-12T00:00:00Z"),
               "today is relative to the Pacific post date")
        let relative=forecast("Reset in 10 minutes.")
        expect(relative.target == posted.addingTimeInterval(600) && relative.relevant(at:posted.addingTimeInterval(599)) &&
               !relative.relevant(at:posted.addingTimeInterval(600)),"relative countdown anchored to post time")
        expect(!relative.relevant(at:posted.addingTimeInterval(-1)),"do not publish an event before its post")
        for line in ["Reset lands by 12pm PST today.", "Reset lands today.", "Reset coming soon.",
                     "Reset lands by 12pm PST. See you tomorrow!", "Reset lands at 4pm PST yesterday.",
                     "Reset lands at 1:00 pm PST.", "Reset lands tomorrow around 25pm PT.",
                     "Reset completed.", "Banked reset is online.", "We flipped the switch for usage limits. Give it 10 minutes to show up."] {
            let report=forecast(line)
            expect(!report.relevant(at:posted) && !report.relevant(at:posted.addingTimeInterval(3600)) &&
                   report.timing(fmt)==nil,"no fallback based on post age: "+line)
        }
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

        // A timed action buried in the public context lane. The accompanying
        // text is not a promise about an individual account.
        let hintID = "2137338978378641753"
        let hintLink = "https://x.com/thsottiaux/status/"+hintID
        let hintText = "At 4pm PST today, something was pressed. It takes 10-15 minutes for the world to notice."
        let hintAt = "2026-12-28T00:04:56Z"
        let hintDate = ISO8601DateFormatter().date(from:hintAt)!
        let contextRow:Object = ["id":hintID,"url":hintLink,"text":hintText,"at":hintAt,
                                 "display_kind":"context","visibility_only":true]
        let previous:Object = ["id":"2136995950824673692","url":"https://x.com/thsottiaux/status/2136995950824673692",
                               "at":"2026-12-27T01:21:52Z",
                               "text":"Plus reset got delayed, but is done now. Tomorrow there is another one. Lands by 4pm PST."]
        let current:Object = ["version":1,"stale":false,"profile":["handle":"thsottiaux"],
                              "fetched_at":hintAt,"tweets":[previous],"radar_context":[contextRow]]
        payload = current
        let mixed = try feed(hintDate)!
        expect(mixed.count==2,"keep the announcement and the newer hint")
        let plan=mixed[0], hint=mixed[1]
        expect(plan.kind == .planned && plan.target == ISO8601DateFormatter().date(from:"2026-12-28T00:00:00Z"),
               "second sentence schedules another reset for tomorrow in Pacific time")
        let twoClocks = ResetPost(id:plan.id,link:plan.url.absoluteString,date:plan.date,
                                 text:"Plus reset completed around 5pm PST. Tomorrow there's another one. Lands by 4pm PST.")
        expect(twoClocks?.kind == .planned && twoClocks?.target == plan.target && twoClocks?.approximate == false,
               "do not transfer the first clock or approximation to tomorrow")
        expect(kind("Tomorrow there is another one. Lands by 4pm PST.")==nil,"another one needs a reset antecedent")
        expect(!plan.relevant(at:hintDate) && plan.relevant(at:plan.date),"elapsed plan correctly expires")
        expect(hint.id==hintID && hint.kind == .hint && hint.url.absoluteString==hintLink &&
               hint.target==nil && !hint.approximate,"indirect action has no invented deadline")
        expect(!hint.relevant(at:hintDate) && !hint.relevant(at:hintDate.addingTimeInterval(7200)),
               "an already pressed button is never upcoming, even before propagation ends")
        expect(ResetFeed.select([.feed:mixed],at:plan.target!.addingTimeInterval(-1)).post==plan &&
               ResetFeed.select([.feed:mixed],at:plan.target!).post==nil,"exact cutoff for the original announcement")
        let elapsed=ResetPost(id:hintID,link:hintLink,date:hintDate,text:"Reset lands by 4pm PST today.")!
        expect(!elapsed.relevant(at:hintDate) && !elapsed.relevant(at:hintDate.addingTimeInterval(600)),
               "late post about 4pm must not become tomorrow's forecast")
        let plannedButton=ResetPost(id:hintID,link:hintLink,date:hintDate,text:"I'll press the reset button at 4pm PST tomorrow.")!
        expect(plannedButton.kind == .hint && plannedButton.relevant(at:hintDate) &&
               fmt.string(from:plannedButton.target!)=="2026-12-29 08:00:00","explicit forecast of a button press is still tentative")
        expect(kind("Pressed the button at 9:15 am PDT. Allow 5–10 mins to propagate.") == .hint,"another phrasing")
        expect(kind("We flipped the switch for usage limits. Give it 10 minutes to show up.") == .hint,"quota reference")
        for noise in ["At 4pm PST I pressed the button.", "Give it 15 mins, should be all set",
                      "The holidays are testing our GPU fleet.", "This may take 10 minutes to propagate.",
                      "At 4pm PT, something was pressed. Nothing to see.",
                      "I pressed the button at 4pm PT. Model release will take 10 minutes to propagate.",
                      "@someone "+hintText, "Just a joke. "+hintText, "Poll: "+hintText,
                      "What if "+hintText, "No reset. "+hintText, "Password reset. "+hintText,
                      "At 4pm PT, I pressed the button. I have a meeting in 10 minutes.",
                      "Maybe tomorrow there is another one. Lands by 4pm PST."] {
            expect(kind(noise)==nil,"ignore unrelated or ambiguous chatter: "+noise)
        }
        var choice = ResetFeed.select([.feed:mixed,.radar:[plan]],at:hintDate)
        expect(choice.post==nil,"no reminder from a past action")
        let radarHint = html.replacingOccurrences(of:sourceID,with:hintID)
            .replacingOccurrences(of:"2026-12-11T21:00:18+00:00",with:hintAt)
            .replacingOccurrences(of:"Reset lands by 8pm PST.",with:hintText)
        let second=ResetSource.radar.posts(in:Data(radarHint.utf8),now:hintDate)!
        choice=ResetFeed.select([.feed:mixed,.radar:second],at:hintDate)
        expect(second==[hint] && choice.post==nil,"neither site can revive this morning's hint")
        var hints=NewsReceipts()
        expect(!hints.markRead(hint,now:hintDate),"no read receipt for suppressed history")
        let futureText="At 4pm PST tomorrow, something will be pressed. It takes 10-15 minutes for the world to notice."
        var futureRow=contextRow
        futureRow["text"]=futureText
        payload["radar_context"]=[futureRow]
        let upcoming = try feed(hintDate)!.last!
        let otherSource=ResetSource.radar.posts(in:Data(radarHint.replacingOccurrences(of:hintText,with:futureText).utf8),now:hintDate)!
        expect(upcoming.kind == .hint && upcoming.target == ISO8601DateFormatter().date(from:"2026-12-29T00:00:00Z"),
               "future wording points to next Beijing morning")
        expect(upcoming.relevant(at:upcoming.target!.addingTimeInterval(-1)) && !upcoming.relevant(at:upcoming.target!),
               "uncertain hint expires as precisely as a firm announcement")
        choice=ResetFeed.select([.feed:[plan,upcoming],.radar:otherSource],at:hintDate)
        expect(otherSource == [upcoming] && choice.post == upcoming && choice.label == "Codex Radar · Codex Reset",
               "two sources attribute the same upcoming hint")
        expect(hints.markRead(upcoming,now:hintDate) && hints.hasRead(otherSource[0]),"cross-source read state for upcoming hints")
        payload=current
        let laterID=String(UInt64(hintID)! + (UInt64(60000)<<22))
        let confirmed=ResetPost(id:laterID,link:"https://x.com/thsottiaux/status/"+laterID,
                                date:hintDate.addingTimeInterval(60),text:"Reset completed.")!
        choice=ResetFeed.select([.feed:mixed,.radar:[confirmed]],at:confirmed.date)
        expect(choice.post==nil && !hints.hasRead(confirmed),"confirmation is silent")
        let sameDay=ResetPost(id:hintID,link:hintLink,date:hintDate,text:"Reset lands by 6pm PST today.")!
        expect(ResetFeed.select([.feed:[sameDay],.radar:[confirmed]],at:confirmed.date).post==nil,
               "early confirmed completion closes same-day announcement")
        expect(ResetFeed.select([.feed:[upcoming],.radar:[confirmed]],at:confirmed.date).post==upcoming,
               "today's confirmation cannot erase a separate forecast for tomorrow")
        let cardPost=ResetPost(id:laterID,link:confirmed.url.absoluteString,date:confirmed.date,text:"Banked reset is online.")!
        expect(ResetFeed.select([.feed:[upcoming],.radar:[cardPost]],at:cardPost.date).post==upcoming,
               "unrelated banked credit should not mask the next forecast")
        expect(ResetFeed.select([.feed:mixed],at:hintDate.addingTimeInterval(21601)).post==nil,"no resurrected old plan")
        let stronger=ResetPost(id:hintID,link:hintLink,date:hintDate,text:"Reset completed.")!
        expect(ResetFeed.select([.feed:[hint],.radar:[stronger]],at:hintDate).post==nil,
               "same-time confirmations and reports of past actions stay silent")
        payload["tweets"]=[contextRow]
        expect(try feed(hintDate)==[hint],"same ID in both arrays")
        payload["tweets"]=[Object]()
        expect(try feed(hintDate)==[hint],"context can be the only source")
        for (field,value) in [("url","https://x.com/impostor/status/"+hintID),("at","2026-12-27T00:04:56Z"),
                              ("text","Reset completed."),("text","Banked reset is online."),("text","It is time")] {
            var copy=contextRow
            copy[field]=value
            payload["radar_context"]=[copy]
            expect(try feed(hintDate)?.isEmpty==true,"context validation: "+field)
        }
        var reply=contextRow
        reply["is_reply"]=true
        payload["radar_context"]=[reply]
        expect(try feed(hintDate)?.isEmpty==true,"exclude a reply about one person")
        payload=current
        payload["profile"]=["handle":"other"]
        expect(try feed(hintDate)==nil,"context must come from Tibo")
        payload=current
        expect(try feed(hintDate.addingTimeInterval(2701))==nil,"reject stale context snapshot")
        payload["stale"]=true
        expect(try feed(hintDate)==nil,"context obeys source freshness")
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
