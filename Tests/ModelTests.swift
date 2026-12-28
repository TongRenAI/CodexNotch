import Foundation
import SQLite3

@main
struct ModelTests {
    static let now = Date(timeIntervalSince1970: 1_797_229_380)
    static var tests = 0
    static func expect(_ b: Bool, _ name: String, line: UInt = #line) {
        guard b else { fatalError("check failed at \(line): \(name)") }
        tests += 1
    }
    static func quota() throws {
        typealias Dict = [String:Any]
        let weekly: Dict = ["windowDurationMins":10080, "usedPercent":25, "resetsAt":1797720996]
        let short: Dict = ["windowDurationMins":300, "usedPercent":81, "resetsAt":1797241000]
        func response(_ bucket: Dict) -> Dict {
            ["result":["rateLimitsByLimitId":["codex":bucket],"rateLimits":["primary":short]]]
        }
        func decode(_ data:Dict) throws -> Weekly {
            let encoded = try JSONSerialization.data(withJSONObject:data)
            return try Weekly.parse(JSONSerialization.jsonObject(with:encoded) as! Dict,now:now)
        }
        let one = try decode(response(["primary":weekly,"secondary":NSNull()]))
        expect(one.remaining==75,"weekly primary")
        expect(one.resets?.timeIntervalSince1970==1797720996,"timestamp seconds")
        expect(try decode(response(["primary":short,"secondary":weekly])).remaining==75,"secondary slot")
        expect(try decode(["result":["rateLimits":["primary":weekly]]]).remaining==75,"legacy")
        expect((try? decode(response(["primary":short]))) == nil,"never show five-hour as weekly")
        expect((try? decode(["result":["rateLimitsByLimitId":["other":["primary":weekly]]]])) == nil,"unrelated bucket")
        expect((try? decode(response(["primary":["windowDurationMins":10080]]))) == nil,"missing usage")
        expect((try? decode(response(["primary":["windowDurationMins":10080,"usedPercent":5,"resetsAt":1]]))) == nil,"expired")
        expect((try? decode(["error":["code":-1]])) == nil,"API error")
        for (used,left) in [(-3,100),(0,100),(100,0),(104,0)] {
            expect(try decode(response(["primary":["windowDurationMins":10080,"usedPercent":used]])).remaining==left,"clamp")
        }
        var state = Readout(activity:.loading,weekly:one,refreshing:false,problem:nil,now:now)
        expect(!state.stale && state.quotaLabel=="75%","clean result")
        state.problem = .timeout
        expect(state.stale && state.quotaLabel=="75%","temporarily stale")
        state.now = now.addingTimeInterval(1801)
        expect(state.visibleQuota==nil && state.quotaLabel=="—","expire stale values")
        state.weekly = Weekly(remaining:32,resets:now.addingTimeInterval(10),checked:now)
        state.now = now.addingTimeInterval(11)
        expect(state.visibleQuota==nil,"never carry values across reset")
        let messages = QuotaClient.request.split(separator:"\n")
        expect(QuotaClient.request.hasSuffix("\n") && messages.count == 3,"protocol framing")
        let methods = try messages.map { (try JSONSerialization.jsonObject(with:Data($0.utf8)) as! Dict)["method"] as! String }
        expect(methods == ["initialize","initialized","account/rateLimits/read"],"only quota read")
    }

    static func sessionData() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("Notch-测试 目录-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:base) }
        let reader = SessionStore(home:base)
        expect((try? reader.read(now:now))==nil,"missing data not idle")
        expect(try FileManager.default.contentsOfDirectory(atPath:base.path).isEmpty,"no implicit database creation")
        var s: OpaquePointer?, t: OpaquePointer?
        defer { reader.close(); sqlite3_close(s); sqlite3_close(t) }
        func sql(_ db:OpaquePointer?,_ text:String) {
            guard sqlite3_exec(db,text,nil,nil,nil)==SQLITE_OK else { fatalError(String(cString:sqlite3_errmsg(db))) }
        }
        let fileS = base.appendingPathComponent("state_5.sqlite")
        let fileT = base.appendingPathComponent("thread_history_1.sqlite")
        precondition(sqlite3_open(fileS.path,&s)==SQLITE_OK)
        precondition(sqlite3_open(fileT.path,&t)==SQLITE_OK)
        sql(s,"PRAGMA journal_mode=WAL; CREATE TABLE threads(id TEXT PRIMARY KEY,name TEXT,cwd TEXT,updated_at INTEGER,originator TEXT,source TEXT,archived INTEGER,agent_role TEXT,attached_thread_parent_id TEXT);")
        sql(t,"PRAGMA journal_mode=WAL; CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,rollout_ordinal INTEGER,started_at INTEGER,status TEXT,completed_at INTEGER);CREATE INDEX pages ON thread_turns(thread_id,rollout_ordinal);")
        sql(t,"CREATE TABLE thread_items(thread_id TEXT,turn_id TEXT,rollout_ordinal INTEGER,item_type TEXT,completed_at_ms INTEGER,item_json TEXT);")
        func id(_ n:Int) -> String { String(format:"00000000-0000-4000-8000-%012x",n) }
        func turn(_ n:Int, _ ordinal:Int, _ status:String) {
            let epoch = Int(now.timeIntervalSince1970) - (3600 - n*20)
            sql(t, "INSERT INTO thread_turns VALUES ('\(id(n))','turn-\(n)-\(ordinal)',\(ordinal),\(epoch),'\(status)',\(status == "inProgress" ? "NULL" : "123"));")
        }
        func add(_ n:Int, source:String="vscode", name:String="相同标题", old:Bool=false,
                 archived:Int=0, agent:Bool=false, parent:Bool=false, origin:String="Codex Desktop") {
            let updated = Int(now.timeIntervalSince1970) - (old ? 87000 : 1)
            let insert = """
            INSERT INTO threads(id,name,cwd,updated_at,originator,source,archived,agent_role,attached_thread_parent_id) VALUES ('\(id(n))','\(name)','/demo/project-\(n)',\(updated),'\(origin)',
            '\(source)',\(archived),\(agent ? "'worker'" : "NULL"),\(parent ? "'parent'" : "NULL"));
            """
            sql(s,insert)
            turn(n,1,"inProgress")
        }
        add(3,source:"cli",name:"",origin:"codex_cli_rs")
        add(1); add(2)
        add(4,source:"{\"subagent\":{\"other\":\"guardian\"}}")
        add(5,old:true)
        add(6,archived:1)
        add(7,agent:true)
        add(8,parent:true)
        add(9); turn(9,2,"interrupted")
        add(10); turn(10,2,"completed")
        add(11); turn(11,2,"failed")
        turn(12,1,"inProgress")
        turn(1,2,"inProgress")
        func record(_ n:Int,_ turn:Int,_ ordinal:Int,_ kind:String,_ json:String,_ complete:Bool=true) {
            sql(t,"INSERT INTO thread_items VALUES ('\(id(n))','turn-\(n)-\(turn)',\(ordinal),'\(kind)',\(complete ? "123" : "NULL"),'\(json)')")
        }
        record(1,1,40,"fileChange",#"{"status":"completed"}"#)
        record(1,2,1,"commandExecution",#"{"command":"never display this","status":"completed","commandActions":[{"type":"unknown"}]}"#)
        record(1,2,2,"reasoning","{}")
        record(2,1,1,"commandExecution",#"{"status":"inProgress"}"#,false)
        record(3,1,1,"webSearch",#"{"action":{"type":"search"}}"#)
        func all() throws -> [Session] { try reader.read(now:now,expanded:true) }
        func details() throws -> [Session] { try all().filter(\.isRunning).sorted { $0.id < $1.id } }
        func ended() throws -> [Session] { try all().filter { !$0.isRunning } }
        let merged = try all()
        expect(merged.map(\.id) == [11,10,9,3,2,1].map(id),"mixed order by latest turn when recency is absent")
        expect(Activity.ready(merged).counter == "3" && merged.count == 6, "badge excludes inactive rows")
        expect(Activity.ready(merged).liveIDs == Set([id(1),id(2),id(3)]),"exact running IDs")
        let afterRestart = try reader.read(now:now,desktopClosed:true,expanded:true)
        expect(afterRestart.map(\.id) == [11,10,9,3].map(id),"restart guard applies only to live desktop rows")
        let before = try reader.read(now:now)
        expect(before.allSatisfy { $0.action == .working },"folded sessions omit action descriptions")
        let detail = try details()
        expect(detail.map { $0.action.label } == ["已运行命令","正在运行命令","已搜索网页"],"independent activity by turn")
        sql(t,"UPDATE thread_items SET completed_at_ms=\(Int64(now.timeIntervalSince1970*1000)),item_json='{\"status\":\"failed\"}' WHERE thread_id='\(id(2))'")
        let changed = try details()
        expect(changed[1].action.warning && changed[1].action.label == "上条命令失败","fresh step failure")
        func atOffset(_ seconds:TimeInterval) throws -> Session {
            try reader.read(now:now.addingTimeInterval(seconds),expanded:true).first { $0.id==id(2) }!
        }
        expect(try atOffset(4.99).action.warning,"a brief failure remains visible")
        expect(try atOffset(5).action == .working,"warning expires at five seconds")
        let later = try atOffset(20)
        expect(later.action == .working && later.executing,"a delayed index cannot hold a running thread in error")
        expect(try atOffset(-60).action == .working,"no future warning after a clock change")
        expect(try reader.read(now:now.addingTimeInterval(20),expanded:true).first { $0.id==id(11) }?.status == .failed,
               "terminal failure stays visible")
        record(2,1,2,"commandExecution",#"{"status":"inProgress"}"#,false)
        expect(try atOffset(1).action.label == "正在运行命令","new work replaces a recent failure immediately")
        expect(SessionAction.labelFor(kind:"fileChange",status:"error",detail:"",completionAge:0.1).warning,"recent edit failure")
        expect(SessionAction.labelFor(kind:"mcpToolCall",status:"error",detail:"",completionAge:8) == .working,"old tool failure")
        expect(SessionAction.labelFor(kind:"commandExecution",status:"failed",detail:"",completionAge:nil) == .working,"missing timestamp cannot pin a warning")
        record(3,1,2,"userMessage","{}")
        expect(try details()[2].action == .working,"new input resets old action")
        record(1,2,3,"commandExecution",#"{"status":"completed","commandActions":[{"type":"read"}]}"#)
        expect(try details()[0].action.label=="已读取文件","read action")
        record(1,2,4,"fileChange",#"{"status":"completed"}"#)
        expect(try details()[0].action.label=="已修改文件","file change")
        record(1,2,5,"mcpToolCall",#"{"status":"waitingOnApproval"}"#,false)
        expect(try details()[0].action.label=="等待确认","explicit approval only")
        record(1,2,6,"commandExecution","not-JSON")
        expect(try details()[0].action == .working,"bad item does not hide the thread")
        let approval=Activity.ready(try reader.read(now:now))
        expect(approval.display == .mixed && approval.counter=="3" && approval.pendingCount==1,"approval while folded keeps active total")
        expect(approval.running.first?.waitingLabel=="等待审批","unrelated output cannot answer a pending approval")
        expect(try details()[0].pending==approval.running[0].pending,"open and closed agree")
        sql(t,"UPDATE thread_items SET completed_at_ms=456 WHERE thread_id='\(id(1))' AND rollout_ordinal=5")
        expect(try Activity.ready(reader.read(now:now)).display == .running,"closed approval clears even if cached JSON still says waiting")
        record(1,2,7,"commandExecution",#"{"status":"inProgress","command":"waitingOnApproval"}"#,false)
        record(1,2,8,"autoApprovalReview",#"{"status":"pendingApproval"}"#,false)
        record(1,2,9,"commandExecution","not-json",false)
        record(1,1,42,"commandExecution",#"{"status":"waitingOnApproval"}"#,false)
        expect(try Activity.ready(reader.read(now:now)).display == .running,"commands, auto review, corrupt items and older turns are not prompts")
        record(1,2,10,"dynamicToolCall",#"{"status":"waitingOnUserInput"}"#,false)
        expect(try details()[0].waitingLabel=="等待输入","explicit waitingOnUserInput")
        sql(t,"UPDATE thread_items SET item_json='{\"status\":\"completed\"}' WHERE thread_id='\(id(1))' AND rollout_ordinal=10")
        expect(try Activity.ready(reader.read(now:now)).display == .running,"answered tool returns to running")
        expect(before.map(\.id) == [id(1),id(2),id(3)], "three unique live sessions in stable order")
        expect(before[0].name == before[1].name && before[0].project != before[1].project, "same-name projects")
        expect(before[2].title == "会话 · 00003","safe unnamed title")
        expect(before[1].link?.absoluteString=="codex://threads/"+id(2),"deep link")
        expect(Session(id:"evil/path",name:"",project:"",started:nil,updated:now).link==nil, "invalid deep link")
        expect(before[0].elapsed(at:now)=="59:40","elapsed")
        expect(before[0].elapsed(at:now.addingTimeInterval(60))=="1:00:40","long elapsed")
        expect(before[0].elapsed(at:now.addingTimeInterval(-9999))=="00:00","clock moves backwards")
        expect(try reader.read(now:now,desktopClosed:true).map(\.id) == [id(3)],"no ghosts when desktop quits")
        expect(try reader.read(now:now,desktopLaunch:now.addingTimeInterval(10)).map(\.id) == [id(3)],"pre-relaunch ghosts")
        expect(Activity.ready(before).caption=="3 个运行中","count 3")
        expect(Activity.ready(before).counter=="3","numeric activity badge")
        expect(Activity.ready([]).counter=="0","idle numeric badge")
        expect(Activity.ready([before[0]]).counter=="1","one numeric badge")
        expect(Activity.ready(Array(repeating:before[0],count:99)).counter=="99","two digits")
        expect(Activity.ready(Array(repeating:before[0],count:100)).counter=="99+","count limit")
        expect(Activity.unavailable.counter=="—" && Activity.loading.counter=="—","not zero on failure")
        expect(Activity.ready(Array(repeating:before[0],count:105)).caption=="99+ 运行中","saturation")
        let old = try ended()
        expect(Set(old.map { $0.id }) == Set([id(9),id(10),id(11)]),"only ended top-level sessions")
        expect(Set(old.map { $0.status.rawValue }) == Set(["completed","failed","interrupted"]),"all three outcomes")
        expect(old.count==3 && old.allSatisfy { $0.link != nil },"history links")
        for n in [4,6,7,8] { turn(n,2,"completed") }
        expect(try ended().count==3,"exclude archived and attached sessions even when closed")
        sql(t,"UPDATE thread_turns SET completed_at=1797229256 WHERE thread_id='\(id(9))' AND status='interrupted'")
        sql(t,"UPDATE thread_turns SET completed_at=1797229310 WHERE thread_id='\(id(10))' AND status='completed'")
        // Switch to the current Codex index schema, interleaving ended and running sessions.
        reader.close()
        sql(s,"ALTER TABLE threads ADD COLUMN recency_at_ms INTEGER DEFAULT 0")
        for (rank,n) in [10,1,9,3,2,11].enumerated() {
            sql(s,"UPDATE threads SET recency_at_ms=\(1797229379000-rank), cwd='/tmp/Studio' WHERE id='\(id(n))'")
        }
        let interleaved = try all()
        expect(interleaved.map(\.id) == [10,1,9,3,2,11].map(id),"desktop recency to the millisecond, no separate groups")
        expect(interleaved.map(\.isRunning) == [false,true,false,true,true,false],"mixed icon states")
        expect(interleaved.allSatisfy { $0.project == "Studio" } && Set(interleaved.map(\.id)).count == 6,"no collapsing identical projects or titles")
        expect(interleaved.filter { !$0.isRunning }.allSatisfy { $0.action == .working },"no action lookup on ended items")
        let ranked = try ended()
        expect(ranked.map { $0.id } == [id(10),id(9),id(11)],"ordered by recency")
        // Very early UTC timestamps can still be in the previous year locally.
        let localYear = Calendar(identifier:.gregorian).component(.year,from:Date(timeIntervalSince1970:123))
        expect(!ranked[0].timestamp(now:now).isEmpty && ranked[2].timestamp(now:now).hasPrefix(String(localYear)+"/"),"local time and older years")
        expect(ranked[0].timestamp(now:now.addingTimeInterval(86400)).hasPrefix("昨天"),"yesterday")
        for (n,caption) in [(3,"2 个运行中"),(2,"运行中"),(1,"空闲")] {
            sql(t,"UPDATE thread_turns SET status='completed', completed_at=1797229380 WHERE thread_id='\(id(n))' AND rollout_ordinal=(SELECT max(rollout_ordinal) FROM thread_turns WHERE thread_id='\(id(n))')")
            expect(Activity.ready(try reader.read(now:now)).caption==caption,caption)
            let snapshot = try all()
            expect(snapshot.count == 6 && snapshot.map(\.id) == interleaved.map(\.id),"completion swaps the icon without losing or reordering a conversation")
            expect(snapshot.first(where:{$0.id==id(n)})?.status == .completed,"completed icon")
            let history = try ended()
            let historyIDs = Set(history.map { $0.id })
            expect(historyIDs.count == history.count && historyIDs.contains(id(n)),"newly closed appears exactly once")
            expect(try reader.read(now:now).allSatisfy { !historyIDs.contains($0.id) },"no active/history overlap")
        }
        let inactive = try all()
        expect(Activity.ready(inactive).counter=="0" && inactive.count==6,"idle still shows all history")
        turn(1,3,"inProgress")
        sql(s,"UPDATE threads SET recency_at_ms=1797229379999 WHERE id='\(id(1))'")
        let resumed = try all()
        expect(resumed.count == 6 && resumed.first?.id == id(1) && resumed.first?.isRunning == true,"resumed thread moves to front once")
        expect(try reader.read(now:now).count==1,"same thread resumed")
        expect(try details()[0].action == .working,"do not inherit actions across turns")
        expect(Activity.unavailable.caption != Activity.ready([]).caption,"failure distinct from idle")
        expect(try ended().allSatisfy { $0.id != id(1) },"reopened hidden from history")
        turn(1,4,"completed")
        expect(try ended().filter { $0.id == id(1) }.count==1,"multiple ended turns merge")
        expect(try ended().first(where:{$0.id == id(3)})?.title=="会话 · 00003","untitled history fallback")
        for n in 20...159 {
            add(n,old:true)
            turn(n,2,"completed")
        }
        let full = try ended()
        expect(full.count == 146 && Set(full.map { $0.id }).count == full.count,"history beyond the first screen and 24 hours")
        sql(s,"UPDATE threads SET archived=1")
        expect(try ended().isEmpty,"no history")
        expect(Activity.ready([]).caption != Activity.unavailable.caption,"empty distinct from unavailable")
        var pending = Readout(activity:.ready(interleaved),now:now,waitingForList:true)
        expect(pending.rowCount==10 && pending.listActivity == .loading && pending.activity.counter=="3","loading reserves one list without changing the live badge")
        pending.waitingForList = false
        expect(pending.rowCount==6 && pending.listActivity == .ready(interleaved),"mixed snapshot drawn")

        // The desktop index is optional, and may arrive or migrate while the app is running.
        let indexDir = base.appendingPathComponent("sqlite")
        expect(!FileManager.default.fileExists(atPath:indexDir.path),"reader never creates catalog")
        try FileManager.default.createDirectory(at:indexDir,withIntermediateDirectories:true)
        var catalog: OpaquePointer?
        defer { sqlite3_close(catalog) }
        precondition(sqlite3_open(indexDir.appendingPathComponent("codex.db").path,&catalog)==SQLITE_OK)
        sql(catalog,"""
            CREATE TABLE local_thread_catalog_hosts(host_id TEXT PRIMARY KEY,host_kind TEXT);
            INSERT INTO local_thread_catalog_hosts VALUES ('local','local'),('remote-ssh-discovered:lab','ssh'),
                ('ssh:work','ssh'),('unrelated','chatgpt');
            CREATE TABLE local_thread_catalog(host_id TEXT, thread_id TEXT, display_title TEXT,
                cwd TEXT, source_updated_at REAL, source_recency_at REAL, source_kind TEXT, thread_source TEXT,
                missing_candidate INTEGER, PRIMARY KEY(host_id,thread_id));
            INSERT INTO local_thread_catalog VALUES
              ('remote-ssh-discovered:lab','\(id(201))','示例    相册','/demo/Gallery',1797229379,1797229375,'vscode','user',0),
              ('ssh:work','\(id(202))','其他会话','/tmp/Gallery',1797229360,0,'cli',NULL,0),
              ('ssh:work','\(id(203))','隐藏','/tmp/Gallery',1797229322,0,'vscode','user',1),
              ('ssh:work','\(id(204))','子任务','/tmp/Gallery',1797229333,0,'vscode','subagent',0),
              ('ssh:work','bad/path','错误 ID','/tmp/Gallery',1797229333,0,'vscode','user',0),
              ('unrelated','\(id(205))','其他产品','/tmp/demo',1797229300,0,'vscode','user',0),
              ('local','\(id(206))','本机副本','/tmp/demo',1797229300,0,'vscode','user',0);
            """)
        add(160)
        sql(s,"UPDATE threads SET recency_at_ms=1797229370000 WHERE id='\(id(160))'")
        let indexed = try all()
        expect(indexed.map(\.id)==[201,160,202].map(id),"local and SSH share recency ordering; unrelated sources filtered")
        expect(indexed[0].name=="示例 相册" && indexed[0].hostLabel=="lab" && indexed[0].project=="Gallery","display name, host and folder")
        expect(indexed[0].link?.absoluteString=="codex://threads/"+id(201),"SSH thread UUID link")
        expect(indexed[0].status == .indexedSSH && !indexed[0].isRunning,"index alone never asserts completed or running")
        expect(try reader.read(now:now).map(\.id)==[id(160)],"no remote guesses without the activity table")
        // Old catalog, fresh desktop turn metadata, no active_chat_turns row.
        let launched=now.addingTimeInterval(-3600)
        let sshStart=now.addingTimeInterval(-240)
        let sshRun=SSHRun(started:sshStart,observed:now.addingTimeInterval(-1),turn:UUID())
        let hints=Dictionary(uniqueKeysWithValues:(201...206).map{(id($0),sshRun)})
        func withSSH(_ expanded:Bool=false) throws -> Activity {
            .ready(try reader.read(now:now,desktopLaunch:launched,expanded:expanded,sshRuns:hints))
        }
        sql(catalog,"UPDATE local_thread_catalog SET source_updated_at=1797229079,source_recency_at=1797229000 WHERE thread_id='\(id(201))'")
        let fallback=try withSSH(),sshDetail=try withSSH(true)
        expect(fallback.counter=="2" && fallback.liveIDs==sshDetail.liveIDs && sshDetail.sessions.count==3,
               "fallback works folded and expanded, even if optional activity table is missing")
        expect(fallback.running.compactMap(\.hostID)==["remote-ssh-discovered:lab"],
               "skip hidden, child, non-SSH and unknown-origin rows")
        let activeSSH=sshDetail.sessions.first{$0.id==id(201)}
        expect(activeSSH?.started==sshStart && activeSSH?.elapsed(at:now)=="04:00" &&
               activeSSH?.link?.absoluteString=="codex://threads/"+id(201),"keep the remote start and stable link")
        expect(try reader.read(now:now,desktopClosed:true,expanded:true,sshRuns:hints).isEmpty,
               "no stream activity with a closed desktop")
        expect(try reader.read(now:now,desktopLaunch:now,sshRuns:hints).map(\.id)==[id(160)],
               "ignore a previous launch")
        expect(try reader.read(now:now,sshRuns:hints).map(\.id)==[id(160)],"unknown desktop cannot supply evidence")
        sql(catalog,"UPDATE local_thread_catalog SET source_updated_at=1797229380,source_recency_at=1797229140 WHERE thread_id='\(id(201))'")
        expect(try withSSH().counter=="1","catalog caught up to a turn with no completion notification")
        expect(try withSSH(true).sessions.first{$0.id==id(201)}?.status == .indexedSSH,"keep historical SSH row after catch-up")
        let clipped=SSHRun(started:sshRun.observed,observed:sshRun.observed,turn:sshRun.turn)
        expect(try reader.read(now:now,desktopLaunch:launched,sshRuns:[id(201):clipped]).map(\.id)==[id(160)],
               "a completed turn stays retired even when only its last progress is in the startup log tail")
        sql(catalog,"UPDATE local_thread_catalog SET source_updated_at=1797229379,source_recency_at=1797229375 WHERE thread_id='\(id(201))'")
        sql(catalog,"""
            CREATE TABLE active_chat_turns(thread_id TEXT, observed_at_ms INTEGER);
            INSERT INTO active_chat_turns VALUES ('\(id(201))',1797229378000),('\(id(201))',1797229379000),
            ('\(id(202))',1797029378000),('\(id(205))',1797229379000);
            """)
        let latest = try all()
        expect(latest.count==3 && latest[0].isRunning && latest[0].elapsed(at:now)=="00:01","only positive fresh SSH activity counts")
        expect(latest[2].status == .indexedSSH,"stale SSH marker ignored")
        let compact = Activity.ready(try reader.read(now:now))
        expect(compact.counter=="2" && compact.liveIDs == Activity.ready(latest).liveIDs,"folded and expanded counts agree")
        let overlap=try withSSH()
        expect(overlap.counter=="2" && overlap.running.first{$0.id==id(201)}?.elapsed(at:now)=="00:01",
               "activity table and log evidence count the same remote chat only once")
        expect(try reader.read(now:now,desktopLaunch:now.addingTimeInterval(10)).isEmpty,"restart rejects stale SSH activity")
        expect(try reader.read(now:now,desktopClosed:true,expanded:true).isEmpty,"desktop is closed")
        sql(catalog,"INSERT INTO local_thread_catalog VALUES ('ssh:work','\(id(201))','同一编号','/tmp/Gallery',1797229370,0,'vscode','user',0)")
        let collisions = try all().filter{$0.id==id(201)}
        expect(collisions.count==2 && collisions[0].key != collisions[1].key && collisions.allSatisfy{!$0.isRunning},"no cross-host activity confusion")
        expect(try withSSH().counter=="1","hostless log metadata cannot resolve a multi-host collision")
        let prefs = base.appendingPathComponent(".codex-global-state.sqlite")
        expect(!FileManager.default.fileExists(atPath:prefs.path),"no settings DB created while reading")
        expect(!reader.readStateAvailable && collisions.allSatisfy { $0.readMarker == .unknown },"no false read state")
        var settings: OpaquePointer?
        defer { sqlite3_close(settings) }
        precondition(sqlite3_open(prefs.path,&settings)==SQLITE_OK)
        sql(settings,"""
            PRAGMA journal_mode=WAL;
            CREATE TABLE settings(scope TEXT,key TEXT,value TEXT, PRIMARY KEY(scope,key)) WITHOUT ROWID;
            INSERT INTO settings VALUES ('other','electron-thread-read-state-v1','bad'),
                                        ('global','electron-thread-read-state-v1','bad');
            """)
        let invalidState = try all()
        expect(invalidState.count==4 && !reader.readStateAvailable,"invalid settings do not hide chats")
        let suffix = String(repeating:"d",count:64)
        let otherSuffix = String(repeating:"f",count:64)
        func publish(_ local:[Int],_ lab:[Int],_ other:[Int],version:Int=1,multiple:Bool=false) throws {
            let buckets = ["local:"+suffix:local.map(id),
                           "remote-ssh-discovered:lab:"+suffix:lab.map(id),
                           "ssh:work:"+otherSuffix:other.map(id),
                           "wrong-host:"+suffix:[id(202)],
                           "bad-suffix:lab":[id(202)]]
            var identities = [suffix:buckets]
            if multiple { identities[otherSuffix] = ["local:"+otherSuffix:[id(160)]] }
            let payload:[String:Any] = ["version":version,"unreadByIdentity":identities,
                                        "legacyMigration":["unreadThreadIdsByHostId":["local":[id(160)]]]]
            let json = String(decoding:try JSONSerialization.data(withJSONObject:payload),as:UTF8.self)
            sql(settings,"UPDATE settings SET value='\(json)' WHERE scope='global'")
        }
        func folded() throws -> Activity { .ready(try reader.read(now:now)) }
        try publish([160,160,1,600],[201,201],[203,204,205])
        let marked = try all()
        let active = Activity.ready(marked)
        expect(reader.readStateAvailable,"recognize sidebar v1")
        expect(marked.map(\.key)==invalidState.map(\.key),"read state never reorders chats")
        expect(active.unreadCount==2 && active.counter=="1","unread and running counters stay independent")
        expect(marked.filter{$0.hostID=="remote-ssh-discovered:lab"}.first?.isUnread==true,"host with colons")
        expect(marked.filter{$0.hostID=="ssh:work"}.allSatisfy{$0.readMarker == .read},"matching UUID on another host is read")
        let compactMarked = try folded()
        expect(compactMarked.unreadCount==2 && compactMarked.liveIDs==active.liveIDs,"folded and open contain same alerts")
        expect(compactMarked.sessions.count==2 && Set(compactMarked.sessions.map(\.key))==Set(active.compact.sessions.map(\.key)),"filter duplicates, archived and missing chats")
        expect(try folded().unreadCount==2,"reading again never clears desktop markers")
        turn(160,2,"completed")
        let done = try folded()
        expect(done.counter=="0" && done.unreadCount==2,"completion keeps unread color at zero")
        try publish([160],[],[])
        expect(try folded().unreadCount==1,"opening SSH leaves local unread")
        try publish([],[],[])
        let allRead = try folded()
        expect(allRead.counter=="0" && allRead.unreadCount==0 && allRead.sessions.isEmpty,"last read clears folded marker and SQL bindings")
        expect(try all().allSatisfy { $0.readMarker == .read },"legacy lists are not current")
        try publish([],[],[202])
        expect(try folded().unreadCount==1,"unread SSH works without a live marker")
        expect(try all().first(where:{$0.id==id(202)})?.isUnread==true,"marking unread in Codex is reflected")
        try publish([160],[],[],version:2)
        expect(try folded().unreadCount==0 && !reader.readStateAvailable,"unsupported settings version")
        try publish([160],[],[],multiple:true)
        expect(try folded().unreadCount==0 && !reader.readStateAvailable,"no cross-account alerts")
        try publish([160],[],[202])
        sql(catalog,"DROP TABLE active_chat_turns")
        expect(try folded().unreadCount==2,"SSH unread survives missing live index")
        expect(try reader.read(now:now,desktopClosed:true).isEmpty,"do not replay desktop marks when closed")
        sql(s,"UPDATE threads SET archived=1 WHERE id='\(id(160))'")
        expect(try folded().unreadCount==1,"archiving an unread conversation clears it from badge")
        sql(s,"UPDATE threads SET archived=0 WHERE id='\(id(160))'")
        sql(catalog,"DROP TABLE local_thread_catalog")
        expect(try all().map(\.id) == [id(160)],"incompatible SSH catalog preserves local list")
        expect(try folded().unreadCount==1,"missing SSH database does not remove local unread")
    }

    static func geometry() {
        let full = CGRect(x:0,y:0,width:1512,height:982)
        let visible = CGRect(x:0,y:0,width:1512,height:950)
        let p = Placement.make(screen:full,visible:visible,left:CGRect(x:0,y:950,width:665,height:32),
                              right:CGRect(x:850,y:950,width:662,height:32),safe:32)
        let f = p.frame(expanded:false,rows:0)
        expect(f.maxY==982 && f.height==32 && f.minX+p.side==665 && f.maxX-p.side==850,"asymmetric housing")
        expect(f == p.frame(expanded:false,rows:100),"no movement when more sessions start")
        expect(f.width==273 && p.side==44,"compact width")
        let wide = p.frame(expanded:true,rows:3)
        expect(wide.midX==f.midX && wide.maxY==f.maxY && wide.width>f.width,"fixed top anchor")
        expect(p.maxListRows==10 && p.frame(expanded:true,rows:18)==p.frame(expanded:true,rows:10),"ten visible rows")
        expect(p.frame(expanded:true,rows:11)==p.frame(expanded:true,rows:10),"eleventh row scrolls")
        for count in 1...10 {
            expect(p.listHeight(rows:count) == Placement.headerHeight+CGFloat(count)*Placement.rowHeight,"grow to ten rows")
        }
        expect(p.listHeight(rows:1) == Placement.headerHeight+Placement.rowHeight,"shrink to one record")
        expect(p.listHeight(rows:0) == p.listHeight(rows:1),"one empty-state slot")
        expect(p.frame(expanded:true,rows:10).minY>full.minY,"fits on this Mac")
        expect(p.frame(expanded:false,rows:6)==f,"unchanged notch")
        for height:CGFloat in [285,330,400,480,600,720,768,900,982,1080] {
            let size = CGRect(x:0,y:0,width:1200,height:height)
            let display = Placement.make(screen:size,visible:size,left:nil,right:nil,safe:0)
            let drawFrame = display.frame(expanded:true,rows:131)
            expect(drawFrame.minY>=0 && drawFrame.maxY==height,"bounded for short screens")
        }
        let other = Placement.make(screen:full,visible:visible,left:nil,right:nil,safe:0)
        expect(!other.hasCameraGap && other.frame(expanded:false,rows:0).maxY==950,"fallback")
    }
    static func main() throws {
        try quota()
        try sessionData()
        geometry()
        print("PASS \(tests) checks · quota · local + SSH sessions · ordering · restarts · display geometry")
    }
}
