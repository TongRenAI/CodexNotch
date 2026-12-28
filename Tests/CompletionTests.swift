import Foundation
import SQLite3

@main struct CompletionTests {
    static var count = 0
    static func check(_ ok: @autoclosure () -> Bool, _ reason: String) {
        guard ok() else { fputs("FAIL \(reason)\n",stderr); exit(1) }
        count += 1
    }
    static func sql(_ db: OpaquePointer?,_ statement: String) {
        if sqlite3_exec(db,statement,nil,nil,nil) != SQLITE_OK {
            fatalError(String(cString:sqlite3_errmsg(db)))
        }
    }
    static func main() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("CodexNotchTests-"+UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at:home.appendingPathComponent("sqlite"),withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:home) }
        var db: OpaquePointer?
        check(sqlite3_open(home.appendingPathComponent("state_5.sqlite").path,&db) == SQLITE_OK,"fixture")
        defer { sqlite3_close_v2(db) }
        let history = home.appendingPathComponent("thread_history_1.sqlite").path
        let ssh = home.appendingPathComponent("sqlite/codex.db").path
        sql(db,"""
        ATTACH DATABASE '\(history)' AS h;
        ATTACH DATABASE '\(ssh)' AS catalog;
        CREATE TABLE threads (id TEXT PRIMARY KEY, name TEXT, cwd TEXT, updated_at INTEGER, originator TEXT,
          archived INTEGER, source TEXT, thread_source TEXT, attached_thread_parent_id TEXT, agent_role TEXT);
        CREATE INDEX by_update ON threads(updated_at);
        CREATE TABLE h.thread_turns (thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, started_at INTEGER,
          completed_at INTEGER, status TEXT, final_agent_item_id TEXT, error_json TEXT);
        CREATE TABLE catalog.local_thread_catalog_hosts(host_id TEXT, host_kind TEXT);
        CREATE TABLE catalog.local_thread_catalog(thread_id TEXT, host_id TEXT, source_kind TEXT,
                                                 thread_source TEXT, missing_candidate INTEGER);
        INSERT INTO catalog.local_thread_catalog_hosts VALUES ('r','ssh'),('l','local'),('r2','ssh');
        """)
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let zero = clock.date(from:"2026-12-14T09:10:00.000Z")!
        func date(_ offset: Double) -> Date { zero.addingTimeInterval(offset) }
        func uuid(_ i: Int) -> String { String(format:"00000000-0000-4000-8000-%012x",i) }
        func key(_ n: Int) -> TurnKey { TurnKey(uuid(n),uuid(n+5000))! }
        func user(_ i: Int,_ state: String,_ source: String = "user",_ when: Int = 4) {
            let t = Int(zero.timeIntervalSince1970)+when
            sql(db,"""
            INSERT INTO threads VALUES ('\(uuid(i))','demo','/test',\(t),'Codex Desktop',0,'vscode','\(source)',NULL,NULL);
            INSERT INTO h.thread_turns VALUES ('\(uuid(i))','\(uuid(5000+i))',1,\(t-30),\(t),'\(state)','final',NULL);
            """)
        }
        user(1,"completed")
        user(2,"completed","realtime_voice")
        user(3,"interrupted")
        user(4,"failed")
        user(5,"inProgress")
        user(6,"completed","subagent")
        user(7,"completed","guardian_review")
        user(8,"completed","user",-1)
        for n in 9...14 { user(n,"completed") }
        sql(db,"""
        UPDATE threads SET attached_thread_parent_id='parent' WHERE id='\(uuid(9))';
        UPDATE threads SET agent_role='worker' WHERE id='\(uuid(10))';
        UPDATE threads SET archived=1 WHERE id='\(uuid(11))';
        UPDATE h.thread_turns SET error_json='{}' WHERE thread_id='\(uuid(12))';
        UPDATE h.thread_turns SET final_agent_item_id=NULL WHERE thread_id='\(uuid(13))';
        UPDATE threads SET source='unknown' WHERE id='\(uuid(14))';
        INSERT INTO catalog.local_thread_catalog VALUES
          ('\(uuid(15))','r','vscode','user',0),('\(uuid(16))','r','vscode','subagent',0),
          ('\(uuid(17))','r','vscode','user',1),('\(uuid(18))','l','vscode','user',0),
          ('\(uuid(19))','r','vscode',NULL,0),('\(uuid(20))','r','unknown','user',0),
          ('\(uuid(21))','r','vscode','user',0),('\(uuid(21))','r2','vscode','user',0),
          ('\(uuid(22))','r','cli','user',0),('\(uuid(23))','r','vscode','user',0);
        """)
        let store = SessionStore(home:home)
        let replies = store.completedReplies(after:zero)
        check(Set(replies.map(\.key)) == Set([key(1),key(2)]),"completed user chat and voice only")
        check(store.completedReplies(after:date(4)).isEmpty,"strict replay cutoff")
        check(store.confirmedSSHChat(key(15).thread),"SSH user")
        for n in 16...21 { check(!store.confirmedSSHChat(key(n).thread),"exclude invalid SSH kind \(n)") }

        func logLine(_ n: Int,_ since: Double) -> String {
            "\(clock.string(from:date(since))) info [electron-message-handler] [desktop-notifications] received turn-complete conversationId=\(uuid(n)) rendererWindowVisible=true turnId=\(uuid(5000+n))"
        }
        func stopLine(_ n: Int,_ since: Double) -> String {
            "\(clock.string(from:date(since))) info [host-app-server-manager] Sending turn interrupt callSite=interruptConversationSelf hostId=r reason=user-stop threadId=\(uuid(n)) turnId=\(uuid(5000+n))"
        }
        let reader = DesktopNotices(root:home)
        let sample = logLine(15,10)
        check(reader.parse(sample)?.key == key(15),"extract valid turn identifiers")
        check(reader.parse(stopLine(15,9))?.kind == .interrupt,"stop message")
        check(reader.parse(sample+" status=failed")?.kind == .interrupt,"explicit failure")
        check(reader.parse(sample+" status=cancelled")?.kind == .interrupt,"explicit cancellation")
        check(reader.parse("trace "+sample) == nil,"embedded string")
        check(reader.parse(sample.replacingOccurrences(of:"received turn-complete",with:"show notification")) == nil,"duplicate OS notification")
        check(reader.parse(sample.replacingOccurrences(of:uuid(15),with:"invalid")) == nil,"invalid thread id")
        check(reader.parse(sample+" turnId="+uuid(18)) == nil,"duplicate field")
        check(reader.parse(sample+String(repeating:"a",count:2500)) == nil,"large log record")

        let gate = CompletionMonitor()
        func feed(_ t: Double, _ events: [FinishEvent]) -> Bool {
            gate.accept(events,now:date(t),after:date(t-15),isSSH:store.confirmedSSHChat)
        }
        check(!feed(1,[]),"empty poll")
        check(feed(5,replies),"multiple local answers coalesce")
        check(!feed(6,replies),"no replay")
        check(!feed(11,[reader.parse(sample)!]),"20 s window crosses hosts")
        check(!feed(27,[reader.parse(logLine(15,26))!]),"same turn not replayed after cooldown")
        check(!feed(31,[reader.parse(logLine(22,30.9))!]),"allow stop event to catch up")
        check(!feed(32,[reader.parse(stopLine(22,30.7))!]),"interrupt from companion suppresses notice")
        check(!feed(33,[reader.parse(logLine(19,31))!]),"unknown source never plays")
        check(!feed(34,[reader.parse(logLine(23,2))!]),"stale signal")
        check(feed(35,[reader.parse(logLine(23,34))!]),"subsequent remote user turn")
        check(!feed(36,[]),"no queued replay")

        let day = home.appendingPathComponent("2026/12/14")
        try fm.createDirectory(at:day,withIntermediateDirectories:true)
        func path(_ pid: Int,_ part: Int,_ owner: Int = 1000) -> URL {
            day.appendingPathComponent("codex-desktop-\(uuid(owner))-\(pid)-t0-i1-000100-\(part).log")
        }
        func append(_ url: URL,_ text: String) throws {
            let f = try FileHandle(forWritingTo:url)
            defer { try? f.close() }
            try f.seekToEnd()
            try f.write(contentsOf:Data(text.utf8))
        }
        let primary = path(100,0), helper = path(101,0), stale = path(200,0,2000)
        for url in [primary,helper,stale] { try Data((logLine(22,0)+"\n").utf8).write(to:url) }
        func read(_ t: Double) -> [FinishEvent] { reader.poll(now:date(t),pid:100,launch:zero) }
        check(read(0).isEmpty,"startup at EOF")
        try append(stale,logLine(15,1)+"\n")
        try append(primary,"unrelated diagnostic\n"+sample)
        check(read(1).isEmpty,"no other process, no partial lines")
        try append(primary,"\n")
        try append(helper,stopLine(15,2)+"\n")
        let batch = read(2.1)
        check(batch.count == 2 && batch.contains { $0.kind == .interrupt },"companion plus split record")
        check(read(3).isEmpty,"consumed bytes only once")
        try Data((logLine(23,4)+"\n").utf8).write(to:path(100,1))
        check(read(6).map(\.key) == [key(23)],"new log segment")
        try Data((logLine(22,7)+"\n").utf8).write(to:primary)
        check(read(7).map(\.key) == [key(22)],"truncation recovery")
        let monitor = CompletionMonitor(notices:reader)
        func tick(_ t: Double) -> Bool { monitor.poll(store:store,now:date(t),pid:100,launch:zero) }
        check(!tick(10),"no prior reply on launch")
        try append(primary,logLine(15,11)+"\n")
        check(tick(12),"integrated live SSH metadata")
        check(!tick(13),"one-shot remote")
        try append(primary,logLine(22,40)+"\n")
        check(!tick(41),"no replay across sleep")
        check(!tick(42),"no replay after wake")
        try append(primary,logLine(23,42.5)+"\n")
        try append(helper,stopLine(23,42.4)+"\n")
        check(!tick(44),"remote interruption")
        user(50,"completed","user",45)
        check(tick(46),"local fallback without desktop notices")
        check(!tick(47),"local once only")
        monitor.reset()
        check(!tick(48),"no replay on re-enable")

        // The SSH badge follows the manager's structured events with its
        // own cursor. It must work before, after, or without the effect player.
        let mainLog=path(301,0,3000), manager=path(302,0,3000)
        func start(_ i:Int,_ t:Double)->String {
            "\(clock.string(from:date(t))) info [AppServerConnection] response_routed broadcastFallback=false conversationId=\(uuid(i)) durationMs=37 errorCode=null hadInternalHandler=false hadPending=true method=turn/start queueWaitMs=3 requestId=x"
        }
        func step(_ i:Int,_ t:Double,_ turn:Int?=nil)->String {
            "\(clock.string(from:date(t))) info [host-app-server-manager] Reasoning summary item completed itemId=demo summary=none summaryPartCount=0 threadId=\(uuid(i)) turnId=\(uuid(turn ?? 5000+i))"
        }
        let activity=SSHActivity(notices:DesktopNotices(root:home))
        func scan(_ t:Double)->[String:SSHRun] {activity.poll(now:date(t),pid:301,launch:zero)}
        try Data().write(to:mainLog)
        try Data(([start(15,1),step(15,5),step(15,117),
                   start(21,110).replacingOccurrences(of:"errorCode=null",with:"errorCode=-1"),
                   start(22,111).replacingOccurrences(of:"turn/start",with:"thread/resume"),
                   start(22,112).replacingOccurrences(of:"hadPending=true",with:"hadPending=false"),
                   start(22,113)+" conversationId="+uuid(15),
                   "quoted "+step(23,100),step(25,100)+" threadId="+uuid(25),
                   step(26,-10),step(27,400),step(28,100)+String(repeating:"x",count:2112)]
                    .joined(separator:"\n")+"\n").utf8).write(to:manager)
        let initial=scan(120)
        check(initial.count==1 && initial[uuid(15)]?.started==date(1) &&
              initial[uuid(15)]?.observed==date(117),"recover one running turn at app launch, reject unrelated and invalid lines")
        check(scan(122)[uuid(15)]?.turn==key(15).turn,"quiet poll keeps the ID")
        try append(manager,start(22,124))
        check(scan(125).count==1,"incomplete start is not a signal")
        try append(manager,"\n")
        check(scan(126)[uuid(22)]?.started==date(124),"count a successful turn/start before the first progress event")
        try append(manager,step(22,127)+"\n")
        try append(mainLog,logLine(15,128)+"\n")
        let one=scan(129)
        check(one.count==1 && one[uuid(22)]?.turn==key(22).turn,"terminal from companion clears only its thread")
        try append(manager,step(15,130)+"\n"+stopLine(22,131)+"\n")
        check(scan(132).isEmpty,"cancelled and delayed duplicate progress cannot revive a closed turn")
        try append(manager,start(15,133)+"\n"+step(15,134,6015)+"\n")
        try append(mainLog,logLine(15,135)+"\n")
        check(scan(136)[uuid(15)]?.started==date(133),"a previous completion cannot close a newer turn")
        try append(manager,step(15,137,7015)+"\n"+step(15,138,6015)+"\n")
        check(scan(139)[uuid(15)]?.turn==UUID(uuidString:uuid(7015)),"switch to newer turn only once without seeing its start")
        try append(mainLog,logLine(15,140).replacingOccurrences(of:uuid(5015),with:uuid(7015))+" status=failed\n")
        check(scan(141).isEmpty,"a failed turn is no longer running")
        try Data((step(23,144)+"\n").utf8).write(to:path(302,1,3000))
        check(scan(146)[uuid(23)]?.started==date(144),"rotated file, progress alone can recover an active turn")
        check(scan(441)[uuid(23)] != nil && scan(445).isEmpty,"drop stale activity after loss of desktop events")
        try append(manager,step(23,446)+"\n")
        check(scan(447)[uuid(23)]?.observed==date(446),"fresh progress after a quiet period")
        check(activity.poll(now:date(448),pid:nil,launch:nil).isEmpty,"closed desktop discards memory")
        check(activity.poll(now:date(449),pid:301,launch:date(448)).isEmpty,"do not inherit events on PID reuse")

        // Turn notifications can be disabled independently of the notch.
        // A post-turn suggestion can also be for an interrupted or older
        // turn, so exercise the real scanner and the real catalog together.
        let postLog=path(400,0,4000), progressLog=path(401,0,4000)
        for file in [postLog,progressLog] { try Data().write(to:file) }
        func post(_ n:Int,_ t:Double,turn:Int?=nil)->String {
            "\(clock.string(from:date(t))) info [cumberbatch] cumberbatch_safety_decision sourceThreadId=\(uuid(n)) sourceTurnId=\(uuid(turn ?? 5000+n)) suppressed=false"
        }
        func replyMonitor()->CompletionMonitor { CompletionMonitor(notices:DesktopNotices(root:home)) }
        var remote=replyMonitor()
        func pollRemote(_ t:Double,_ launch:Double=0)->Bool {
            remote.poll(store:store,now:date(t),pid:400,launch:date(launch))
        }
        func progress(_ s:String) throws {try append(progressLog,s+"\n")}
        func signal(_ s:String) throws {try append(postLog,s+"\n")}
        try progress(step(15,480))
        try signal(post(15,481))
        check(!pollRemote(500),"no startup replay of post-turn evidence")
        try progress(step(15,501))
        try signal(post(15,504))
        check(!pollRemote(505),"old catalog schema cannot prove a fallback")
        sql(db,"""
            ALTER TABLE catalog.local_thread_catalog ADD COLUMN source_updated_at REAL;
            ALTER TABLE catalog.local_thread_catalog ADD COLUMN source_recency_at REAL;
            CREATE TABLE catalog.active_chat_turns(thread_id TEXT);
            """)
        func snapshot(_ n:Int,_ updated:Double,_ recency:Double) {
            sql(db,"UPDATE catalog.local_thread_catalog SET source_updated_at=\(date(updated).timeIntervalSince1970), source_recency_at=\(date(recency).timeIntervalSince1970) WHERE thread_id='\(uuid(n))'")
        }
        snapshot(15,503,470)
        check(pollRemote(506),"retry after catalog sync without a desktop notification")
        check(!pollRemote(507),"the inferred reply fires once")
        try signal(logLine(15,508))
        check(!pollRemote(509),"explicit notice after fallback deduplicates")
        check(!pollRemote(522),"cooldown does not queue a second scene")
        try signal(post(15,524))
        check(!pollRemote(526),"delayed duplicate cannot replay after cooldown")

        // Isolated rounds, including both orderings of the two desktop logs.
        func beginRemote(_ t:Double=600) {
            remote=replyMonitor()
            precondition(!pollRemote(t))
            snapshot(15,t+5,t-10)
        }
        func noReply(_ title:String, _ events:[String], _ notices:[String], _ time:Double=611) throws {
            beginRemote()
            for line in events {try progress(line)}
            for line in notices {try signal(line)}
            check(!pollRemote(time),title)
        }
        try noReply("catalog update and silence alone",[step(15,601)],[])
        try noReply("post without matching live progress",[],[post(15,610)])
        try noReply("start alone has no turn id",[start(15,601)],[post(15,610)])
        try noReply("wrong turn",[step(15,601,991)],[post(15,610)])
        try noReply("fork copied a turn from another chat",[step(22,601,5015)],[post(15,610)])
        try noReply("new start supersedes old proof",[step(15,601),start(15,608)],[post(15,610)])
        try noReply("later progress invalidates older prediction",[step(15,601),step(15,610.5)],[post(15,610)])
        try noReply("post-stop suggestion is not a successful reply",[step(15,601),stopLine(15,604)],[post(15,610)])
        try noReply("explicit error overrides the fallback",[step(15,601)],[post(15,610),logLine(15,605)+" status=failed"])
        try noReply("quoted diagnostic",[step(15,601)],["log "+post(15,610)])
        try noReply("duplicate turn field",[step(15,601)],[post(15,610)+" sourceTurnId="+uuid(5015)])
        try noReply("unrecognized changed schema",[step(15,601)],[post(15,610)+" status=failed"])
        try noReply("malformed ID",[step(15,601)],[post(15,610).replacingOccurrences(of:uuid(5015),with:"bad")])
        try noReply("wrong process category",[step(15,601)],[post(15,610).replacingOccurrences(of:"[cumberbatch]",with:"[other]")])
        try noReply("wake drops progress and follow-up",[step(15,601)],[post(15,610)],624)
        beginRemote()
        try progress(step(15,601))
        check(!pollRemote(602),"observing progress is silent")
        try signal(post(15,610))
        check(!pollRemote(610.2),"allow late interrupt from the other file")
        try progress(stopLine(15,604))
        check(!pollRemote(612),"late interrupt vetoes matching post")
        beginRemote()
        try progress(step(15,601))
        check(!pollRemote(602),"progress before PID reuse")
        check(!pollRemote(603,603),"reused PID resets progress")
        try signal(post(15,610))
        check(!pollRemote(611,603),"post cannot inherit progress across launches")
        beginRemote()
        try progress(step(15,601))
        try signal(post(15,610))
        sql(db,"INSERT INTO catalog.active_chat_turns VALUES ('\(uuid(15))')")
        check(!pollRemote(611),"explicit active marker vetoes the fallback")
        sql(db,"DELETE FROM catalog.active_chat_turns")
        snapshot(15,601,595)
        check(!pollRemote(612),"stale host update")
        snapshot(15,605,604)
        check(!pollRemote(613),"newer user input")
        snapshot(15,650,591)
        check(!pollRemote(614),"future host update")
        snapshot(15,605,590)
        check(pollRemote(615),"freshly corroborated reply")
        beginRemote()
        for n in 16...21 {
            snapshot(n,605,590)
            try progress(step(n,601))
            try signal(post(n,610))
        }
        check(!pollRemote(611),"local, helper, missing, ambiguous and invalid rows are never SSH completions")
        beginRemote()
        try progress(step(15,601))
        try signal(post(15,610).replacingOccurrences(of:"suppressed=false",with:"suppressed=true"))
        check(pollRemote(611),"suggestion visibility is unrelated to the reply")
        beginRemote()
        try signal(post(15,605))
        check(!pollRemote(606),"unproven candidate waits")
        try signal(logLine(15,607))
        check(pollRemote(608),"direct notice supersedes pending follow-up")
        beginRemote()
        try progress(step(15,601))
        try signal(post(15,610))
        check(pollRemote(611),"SSH reply in a multi-host burst")
        snapshot(22,616,600)
        try progress(step(22,615))
        try signal(post(22,620))
        check(!pollRemote(622),"two SSH replies within 20 seconds coalesce")
        beginRemote()
        try progress(step(15,601))
        for t in stride(from:610,through:730,by:10) {precondition(!pollRemote(Double(t)))}
        snapshot(15,724,595)
        try signal(post(15,732))
        check(!pollRemote(733),"old progress cannot establish a new completion")
        beginRemote()
        try progress(step(15,601))
        for t in stride(from:610,through:640,by:10) {precondition(!pollRemote(Double(t)))}
        try signal(post(15,642))
        check(!pollRemote(643),"delayed catch-up for an old host snapshot")
        // A suggestion is never a terminal event for the running-count reader.
        try progress(step(15,651))
        try signal(post(15,658))
        let badge=SSHActivity(notices:DesktopNotices(root:home))
        check(badge.poll(now:date(659),pid:400,launch:date(650))[uuid(15)]?.turn==key(15).turn,
              "the activity cursor ignores post-turn candidates")
        store.close()
        // A new segment must report the original conversation ID to the
        // completion gate, so desktop events still deduplicate correctly.
        let at=Int(date(50).timeIntervalSince1970)
        sql(db,"""
            ALTER TABLE threads ADD COLUMN recency_at_ms INTEGER;
            ALTER TABLE threads ADD COLUMN rollout_path TEXT;
            UPDATE threads SET updated_at=\(at),recency_at_ms=\((at-1)*1000+320),
              rollout_path='/demo/rollout-test-\(uuid(3))_\(uuid(90)).jsonl' WHERE id='\(uuid(3))';
            INSERT INTO h.thread_turns VALUES ('\(uuid(90))','\(uuid(5091))',1,\(at-1),\(at),'completed','final',NULL);
            """)
        let resumed=store.completedReplies(after:date(48))
        check(resumed.count==1 && resumed[0].key==TurnKey(uuid(3),uuid(5091)),"completion keeps the public ID on a resumed thread")
        sql(db,"UPDATE h.thread_turns SET started_at=\(at-10) WHERE thread_id='\(uuid(90))'")
        let steered=store.completedReplies(after:date(48))
        check(steered.count==1 && steered[0].key==resumed[0].key,"later recency in the same turn preserves the completion identity")
        sql(db,"UPDATE threads SET recency_at_ms=\((at+1)*1000) WHERE id='\(uuid(3))'")
        check(store.completedReplies(after:date(48)).isEmpty,"never use a segment ending before the latest input")
        sql(db,"UPDATE threads SET recency_at_ms=\((at-1)*1000+320) WHERE id='\(uuid(3))'")
        sql(db,"UPDATE h.thread_turns SET status='interrupted' WHERE thread_id='\(uuid(90))'")
        check(store.completedReplies(after:date(48)).isEmpty,"do not play a completion for an interrupted segment")
        store.close()
        let scene = FireworkScene()
        check(scene.sparks.count > 10000 && MemoryLayout<Spark>.stride == 80,"uniform layout")
        check(scene.sparks.filter { $0.style.z == 3 }.count == 9,"nine ascents")
        check(scene.sparks.filter { $0.style.z == 4 }.count == 37*12,"staggered heart clusters")
        check(scene.sparks.allSatisfy { $0.center.z >= 0 && $0.center.w > 0 && $0.origin.w > 0 &&
                    $0.center.z.isFinite && $0.speed.x.isFinite && $0.speed.y.isFinite }, "finite trajectories")
        print("PASS \(count) completion, log cursor, interruption, cooldown and scene checks")
    }
}
