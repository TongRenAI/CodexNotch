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
