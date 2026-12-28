import Foundation
import SQLite3

/// Completely synthetic, local fixtures. Never post a question or approve a command.
@main struct WaitingTests {
    typealias Fields=[String:Any]
    static let tid="10000000-0000-4000-8000-000000000001"
    static let turn="20000000-0000-4000-8000-000000000002"
    static let iso:ISO8601DateFormatter={
        let value=ISO8601DateFormatter()
        value.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return value
    }()
    static let now=Date(timeIntervalSince1970:1797321000)
    static var checks=0
    static func check(_ condition:Bool,_ description:String) {
        guard condition else {fatalError(description)}
        checks+=1
    }
    static func json(_ object:Any)->String {
        String(decoding:try! JSONSerialization.data(withJSONObject:object,options:[.sortedKeys]),as:UTF8.self)
    }
    static func event(_ type:String,_ extra:Fields=[:],source:String="event_msg")->Data {
        // As on disk, the event type precedes potentially long tool arguments.
        let fields=json(extra)
        let suffix=extra.isEmpty ? "":","+fields.dropFirst().dropLast()
        let line="{\"timestamp\":\"\(iso.string(from:now))\",\"type\":\"\(source)\",\"payload\":{\"type\":\"\(type)\"\(suffix)}}\n"
        return Data(line.utf8)
    }
    static func ask(_ id:String,_ count:Int=1,async:Bool=true,status:String="completed")->Data {
        let name=async ? "request_user_input_async":"request_user_input"
        let args=json(["questions":Array(repeating:["title":"测试"],count:count)])
        return event("function_call",["name":name,"arguments":args,"call_id":id,"status":status],source:"response_item")
    }
    static func receipt(_ id:String,_ accepted:Bool=true)->Data {
        event("function_call_output",["call_id":id,"output":json(["accepted":accepted])],source:"response_item")
    }
    static func reply(_ id:String,_ indexes:[Int],role:String="user",prefix:String="")->Data {
        let items=indexes.map {["questionItemId":json(["request_user_input_async",id,$0]),"answer":"示例"]}
        let text=prefix+"<send_user_message_question_reply>\n"+json(items)+"\n</send_user_message_question_reply>"
        return event("message",["role":role,"content":[["type":"input_text","text":text]]],source:"response_item")
    }
    static var start:Data {event("task_started",["turn_id":turn])}
    static func protocolChecks() {
        var r=TurnRequests(thread:tid,turn:turn)
        func accept(_ data:Data) {r.accept(data,iso:iso,now:now.addingTimeInterval(7))}
        accept(ask("too-early"))
        check(r.pending.isEmpty,"ignore unbound records")
        accept(start)
        accept(ask("fail",status:"failed"))
        accept(ask("bad",0))
        accept(event("exec_approval_request",["call_id":"auto","approvals_reviewer":"auto_review"]))
        accept(event("exec_approval_request",["call_id":"auto2","auto_review":true]))
        accept(event("exec_approval_request",["call_id":"other","thread_id":turn]))
        accept(event("request_user_input",["call_id":"wrong","turn_id":tid]))
        accept(event("function_call",["name":"exec_command","arguments":"request_user_input_async"],source:"response_item"))
        check(r.pending.isEmpty,"no automatic reviews, invalid questions or unrelated tool matches")
        // Tool names and the reply envelope can appear after long metadata.
        let padding=String(repeating:"x",count:4096)
        func padded(_ value:Data)->Data {
            let s=String(decoding:value,as:UTF8.self)
            let parts=s.components(separatedBy:"\"payload\":{\"type\":\"")
            precondition(parts.count==2)
            let rest=parts[1]
            let i=rest.firstIndex(of:",")!
            return Data((parts[0]+"\"payload\":{\"type\":\""+String(rest[..<i])+",\"aux\":\""+padding+"\""+String(rest[i...])).utf8)
        }
        accept(padded(ask("after-metadata")))
        accept(receipt("after-metadata"))
        check(r.pending.first?.nonblocking==true,"late field after a long metadata prefix")
        accept(padded(reply("after-metadata",[0])))
        check(r.pending.isEmpty,"late matching answer clears the pending question")
        accept(padded(event("function_call",["name":"exec_command","arguments":"request_user_input_async","call_id":"ordinary"],source:"response_item")))
        check(r.pending.isEmpty,"mentions in ordinary tool arguments are not questions")
        accept(ask("a",2))
        accept(receipt("a"))
        check(r.pending==[WaitRequest(kind:.input,id:turn+"/a",since:now,nonblocking:true)],"delivery receipt is not a reply")
        accept(reply("a",[0]))
        accept(reply("a",[0,-1,2]))
        accept(reply("x",[1]))
        accept(reply("a",[1],role:"assistant"))
        accept(reply("a",[1],prefix:"引用"))
        check(r.pending.count==1,"partial and nonmatching replies")
        accept(ask("b"))
        accept(event("apply_patch_approval_request",["call_id":"manual"]))
        check(r.pending.count==3,"overlapping prompts")
        accept(reply("a",[1]))
        accept(receipt("b",false))
        check(r.pending.map(\.kind)==[.approval],"failed delivery cleared")
        accept(event("apply_patch_approval_decision",["call_id":"manual","decision":"denied"]))
        check(r.pending.isEmpty,"denial ends a wait")
        accept(ask("sync",async:false))
        check(r.pending.count==1,"synchronous input")
        accept(receipt("sync"))
        check(r.pending.isEmpty,"synchronous output ends wait")
        accept(event("request_permissions",["request_id":"permission"]))
        check(r.pending.first?.kind == .approval,"permissions")
        accept(event("server_request_resolved",["request_id":"permission"]))
        check(r.pending.isEmpty,"request resolved")
        accept(event("exec_approval_request",["call_id":"manual2"]))
        check(r.pending.first?.kind == .approval,"wait before running")
        accept(event("exec_command_begin",["call_id":"manual2"]))
        check(r.pending.isEmpty,"start clears approval before long command ends")
        accept(event("request_permissions",["request_id":42]))
        check(r.pending.count==1,"integer request ID")
        accept(event("request_permissions_response",["request_id":42]))
        check(r.pending.isEmpty,"integer request resolved")
        check(SessionAction.labelFor(kind:"commandExecution",status:"waitingOnApproval",detail:"",completionAge:15).label=="已运行命令","no stale approval label")
        accept(ask("c",2))
        accept(reply("c",[1,0]))
        check(r.pending.isEmpty,"out-of-order group")
        accept(ask("d"))
        accept(event("turn_aborted",["turn_id":turn]))
        accept(ask("e"))
        check(r.ended && r.pending.isEmpty,"ignore all events after cancellation")
    }
    static func makeSession(_ id:String,_ prompts:[WaitRequest]=[])->Session {
        Session(id:id,name:id,project:"test",started:now,updated:now,pending:prompts)
    }
    private final class Preferences:UserDefaults {
        var values=[String:[String]]()
        override func stringArray(forKey key:String)->[String]? {values[key]}
        override func set(_ value:Any?,forKey key:String) {values[key]=value as? [String]}
        override func removeObject(forKey key:String) {values[key]=nil}
    }
    static func ignoreChecks() {
        let saved=Preferences()
        var reminders=QuestionReminders(defaults:saved)
        var stream=TurnRequests(thread:tid,turn:turn)
        func accept(_ data:Data) {stream.accept(data,iso:iso,now:now)}
        accept(start)
        for id in ["first","second"] {
            accept(ask(id,2))
            accept(receipt(id))
            accept(reply(id,[1,0]))
        }
        accept(ask("third",2))
        accept(receipt("third"))
        let request=stream.pending[0]
        var question=makeSession(tid,stream.pending)
        question.readMarker = .unread
        let other=makeSession("other")
        let rows=[question,other]
        var view=reminders.display(rows)
        let choice=view.sessions[0].questionChoices[0]
        var signals=IndicatorSignals()
        check(view.display == .mixed && view.pendingCount==1 && view.counter=="2","two active, one async prompt")
        check(signals.needsInput(view,now:now),"arrival still flashes")
        check(question.waitDuration(at:now.addingTimeInterval(139))=="02:19","unanswered prompts have no timeout")
        check(reminders.perform(choice,on:&view),"ignore selected question")
        check(!reminders.perform(choice,on:&view),"repeated action cannot undo itself")
        check(view.display == .running && view.pendingCount==0 && view.counter=="2" && view.unreadCount==1,
              "only the local attention state changes")
        check(view.sessions[0].waitingLabel==nil && view.sessions[0].action==question.action,"restore running detail")
        check(stream.pending==[request] && question.pending==[request],"the event ledger is unmodified")
        check(view==reminders.display(rows) && view.compact.sessions==Array(reminders.display(Array(rows.reversed())).compact.sessions.reversed()),
              "compact refresh and reordered snapshots respect dismissal")
        check(!signals.needsInput(reminders.display(rows),now:now.addingTimeInterval(300)),
              "no five-minute nudge after ignore")
        check(saved.values.count==1 && saved.values.values.first?.count==1 &&
              saved.values.values.first?.first?.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil,
              "persist only one opaque digest")
        var restarted=QuestionReminders(defaults:saved)
        check(restarted.display([]).pendingCount==0 && restarted.display(rows)==view,"restart and cursor warm-up")
        let restore=view.sessions[0].questionChoices[0]
        var stale=Activity.ready([other])
        check(!restarted.perform(restore,on:&stale),"closed row is not restorable")
        check(restarted.perform(restore,on:&view) && view == .ready(rows) && saved.values.isEmpty,
              "undo only while this exact question is still open")
        check(restarted.perform(choice,on:&view),"re-ignore")
        var remote=question
        remote.hostID="remote-ssh-discovered:demo"
        let isolated=restarted.display([question,remote,makeSession("sibling",[request])])
        check(isolated.pendingCount==2 && !isolated.sessions[0].needsUser && isolated.sessions[1].needsUser,
              "other hosts and other threads still alert")
        accept(reply("third",[0]))
        check(restarted.display([makeSession(tid,stream.pending)]).pendingCount==0,"partial reply does not re-arm")
        accept(ask("fourth"))
        accept(receipt("fourth"))
        let followup=restarted.display([makeSession(tid,stream.pending)])
        check(followup.pendingCount==1 && followup.sessions[0].pending.map(\.id)==[turn+"/fourth"] &&
              signals.needsInput(followup,now:now.addingTimeInterval(310)),"new question in same turn alerts")
        accept(reply("third",[1]))
        var afterReply=restarted.display([makeSession(tid,stream.pending)])
        check(!restarted.perform(restore,on:&afterReply) && !restarted.perform(choice,on:&afterReply) &&
              afterReply.pendingCount==1,"stale menu never applies to a replacement")
        accept(reply("fourth",[0]))
        check(restarted.display([makeSession(tid,stream.pending)]).sessions[0].questionChoices.isEmpty,
              "actual replies remove actions")
        let nextTurn=WaitRequest(kind:.input,id:"next/third",since:now,nonblocking:true)
        check(restarted.display([makeSession(tid,[nextTurn])]).pendingCount==1,"same call on another turn")
        let blocking=WaitRequest(kind:.input,id:request.id,since:now)
        let approval=WaitRequest(kind:.approval,id:request.id,since:now)
        var mandatory=restarted.display([makeSession(tid,[blocking,approval])])
        check(mandatory.display == .waiting && mandatory.sessions[0].pending.count==2 &&
              mandatory.sessions[0].questionChoices.isEmpty,"blocking signals can never be muted, even on ID collision")
        check(!restarted.perform(choice,on:&mandatory) &&
              !restarted.perform(QuestionChoice(session:tid,request:approval,ignored:false),on:&mandatory),
              "no path to dismiss an approval")
        var many=QuestionReminders()
        var group=many.display([makeSession(tid,[request,nextTurn,approval])])
        check(group.sessions[0].questionChoices.count==2 && many.perform(choice,on:&group) &&
              group.sessions[0].pending==[nextTurn,approval] && group.display == .waiting,
              "choose just one of two async requests alongside a blocking approval")
    }
    static func clocks() {
        let one=WaitRequest(kind:.input,id:"a",since:now)
        let two=WaitRequest(kind:.approval,id:"b",since:now.addingTimeInterval(60))
        var a=makeSession("1",[one]),b=makeSession("2")
        let c=makeSession("3")
        var signals=IndicatorSignals()
        func pulse(_ rows:[Session],_ seconds:Double)->Bool {
            signals.needsInput(.ready(rows),now:now.addingTimeInterval(seconds))
        }
        check(Activity.ready([a]).display == .waiting,"stopped ring")
        let mixed=Activity.ready([a,b,c])
        check(mixed.display == .mixed && mixed.pendingCount==1 && mixed.counter=="3","unfinished count")
        check(mixed.compact==mixed && mixed.display.spinning && mixed.display.orange,"mixed state")
        check(pulse([a,b,c],0) && !pulse([a,b,c],1),"initial hint once")
        check(!signals.needsInput(.unavailable,now:now.addingTimeInterval(3)),"temporary outage")
        check(!pulse([c,b,a],59),"reorder or reconnect")
        b.pending=[two]
        check(pulse([a,b,c],60),"second waiting thread")
        check(!pulse([b,a,c],299.999) && pulse([a,b,c],300),"first deadline")
        check(!pulse([a,b,c],359) && pulse([a,b,c],360),"second deadline")
        check(!pulse([a,b,c],600) && !pulse([a,b,c],3600),"one follow-up per request")
        a.pending=[two,one]
        check(pulse([a,b,c],3610) && !pulse([a,b,c],4000),"new request after long sleep")
        check(a.waitingLabel=="等待输入和审批" && a.waitDuration(at:now.addingTimeInterval(64))=="01:04","earliest wait")
        a.pending=[]
        b.status = .interrupted
        check(!pulse([a,b,c],4001) && Activity.ready([a,b,c]).display == .running,"reply and termination")
        var remote=a
        remote.hostID="remote-ssh-discovered:test"
        a.pending=[one]
        remote.pending=[one]
        check(pulse([a,remote],0) && !pulse([a,remote],2),"coalesce simultaneous starts")
        check(!pulse([remote],299) && pulse([remote],300) && !pulse([remote],301),"independent host keys")
        a.status = .completed
        a.readMarker = .unread
        check(!signals.unread(.ready([a,remote]),available:true,looking:false,now:now),"launch baseline even while waiting")
        check(!signals.unread(.ready([a]),available:true,looking:false,now:now),"waiting transition does not replay unread arrival")
        check(signals.unread(.ready([a]),available:true,looking:false,now:now.addingTimeInterval(1800)),"unread timer independent from foreground activity")
    }
    static func streams() throws {
        let fm=FileManager.default
        let home=fm.temporaryDirectory.appendingPathComponent("Notch-状态-\(UUID().uuidString)")
        let dir=home.appendingPathComponent("sessions/2026/12/15")
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:home)}
        let file=dir.appendingPathComponent("rollout-test-\(tid).jsonl")
        let old=event("task_started",["turn_id":tid])+ask("old")
        let offset=Int64(old.count)
        try (old+start+ask("a")+receipt("a")).write(to:file)
        func append(_ data:Data) throws {
            let write=try FileHandle(forWritingTo:file)
            defer{try? write.close()}
            _=try write.seekToEnd()
            try write.write(contentsOf:data)
        }
        let reader=WaitingStream(home:home)
        func read(_ url:URL=file,_ start:Int64=offset,_ t:String=turn)->[WaitRequest] {
            reader.read(.init(path:url.path,turn:t,offset:start),thread:tid,now:now)
        }
        check(read(file,0).isEmpty && read(file,-1).isEmpty,"wrong turn or offset")
        check(read()==[WaitRequest(kind:.input,id:turn+"/a",since:now,nonblocking:true)] && read().count==1,"start offset and quiet poll")
        try (old+start+ask("b")+receipt("b")).write(to:file)
        try fm.setAttributes([.modificationDate:now],ofItemAtPath:file.path)
        check(read().map(\.id)==[turn+"/b"],"same length rewrite")
        try (old+start+ask("a")+receipt("a")).write(to:file)
        check(read().map(\.id)==[turn+"/a"],"restart cursor")
        let part=reply("a",[0])
        try append(Data(part.dropLast(2)))
        check(read().count==1,"partial record does not clear")
        try append(Data(part.suffix(2)))
        check(read().isEmpty,"partial record retried")
        let link=dir.appendingPathComponent("rollout-link-\(tid).jsonl")
        try fm.createSymbolicLink(at:link,withDestinationURL:file)
        let outside=home.appendingPathComponent(file.lastPathComponent)
        try (old+start+ask("x")).write(to:outside)
        try append(ask("x"))
        check(read(link).isEmpty && read(outside).isEmpty && read(file,Int64.max).isEmpty,"untrusted path, symlink and EOF")
        check(read().count==1,"valid file still readable")
        try (old+start+ask("long")+Data(repeating:0x41,count:5*1024*1024)+Data([10])+reply("long",[0])+ask("y")).write(to:file,options:.atomic)
        check(read().isEmpty && read().map(\.id)==[turn+"/y"],"bounded backlog, skip oversized record and replace inode")
        try append(event("task_complete",["turn_id":turn]))
        check(read().isEmpty,"terminal event")
        reader.retain([])
        try (old+start+ask("live")+receipt("live")).write(to:file,options:.atomic)
        var state:OpaquePointer?,history:OpaquePointer?
        let store=SessionStore(home:home)
        defer {store.close();sqlite3_close(state);sqlite3_close(history)}
        func run(_ db:OpaquePointer?,_ text:String) {
            if sqlite3_exec(db,text,nil,nil,nil) != SQLITE_OK {fatalError(String(cString:sqlite3_errmsg(db)))}
        }
        precondition(sqlite3_open(home.appendingPathComponent("state_5.sqlite").path,&state)==SQLITE_OK)
        precondition(sqlite3_open(home.appendingPathComponent("thread_history_1.sqlite").path,&history)==SQLITE_OK)
        let unix=Int(now.timeIntervalSince1970)
        run(state,"""
            CREATE TABLE threads(id TEXT PRIMARY KEY,name TEXT,cwd TEXT,updated_at INTEGER,originator TEXT,source TEXT,
            archived INTEGER,agent_role TEXT,attached_thread_parent_id TEXT,rollout_path TEXT);
            INSERT INTO threads VALUES ('\(tid)','Demo','/tmp/test',\(unix),'Codex Desktop','vscode',0,NULL,NULL,'\(file.path.replacingOccurrences(of:"'",with:"''"))');
            """)
        run(history,"""
            CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,rollout_ordinal INTEGER,started_at INTEGER,status TEXT,
            completed_at INTEGER,rollout_byte_offset INTEGER);
            CREATE TABLE thread_items(thread_id TEXT,turn_id TEXT,rollout_ordinal INTEGER,item_type TEXT,completed_at_ms INTEGER,item_json TEXT);
            INSERT INTO thread_turns VALUES ('\(tid)','\(turn)',1,\(unix),'inProgress',NULL,\(offset));
            INSERT INTO thread_items VALUES ('\(tid)','\(turn)',1,'dynamicToolCall',NULL,'{"status":"waitingOnUserInput"}');
            INSERT INTO thread_items VALUES ('\(tid)','\(turn)',2,'commandExecution',NULL,'{"status":"waitingOnApproval"}');
            INSERT INTO thread_items VALUES ('\(tid)','\(turn)',3,'commandExecution',NULL,'invalid');
            INSERT INTO thread_items VALUES ('\(tid)','\(tid)',4,'commandExecution',NULL,'{"status":"pendingApproval"}');
            """)
        for ordinal in 5...50 {
            run(history,"INSERT INTO thread_items VALUES ('\(tid)','\(turn)',\(ordinal),'commandExecution',NULL,'{\"status\":\"inProgress\"}');")
        }
        func evaluate(_ expanded:Bool=false)throws->Activity {
            .ready(try store.read(now:now,expanded:expanded))
        }
        let snapshot=try evaluate()
        check(snapshot.counter=="1" && snapshot.pendingCount==1 && snapshot.display == .waiting,"one row per waiting thread")
        check(snapshot.running.first?.pending.count==3 && snapshot.running.first?.waitingLabel=="等待输入和审批",
              "async, blocking input and approval all survive >32 later rows")
        var reminders=QuestionReminders()
        var isolated=snapshot
        let chosen=isolated.sessions[0].questionChoices[0]
        check(reminders.perform(chosen,on:&isolated) && isolated.display == .waiting &&
              isolated.sessions[0].pending.map(\.kind).contains(.input) && isolated.sessions[0].pending.count==2,
              "ignoring an async prompt preserves both indexed blocking items")
        try append(event("request_user_input",["call_id":"live-blocking"]))
        check(try evaluate().sessions[0].pending.count==3,"a blocking event still deduplicates its indexed status")
        try append(event("request_user_input_response",["call_id":"live-blocking"]))
        check(try evaluate(true).running.first?.pending == snapshot.running.first?.pending,"expanded and compact agree")
        run(history,"UPDATE thread_items SET completed_at_ms=10 WHERE rollout_ordinal=1")
        try append(reply("live",[0]))
        check(try evaluate().running.first?.waitingLabel=="等待审批","one wait remains")
        run(history,"UPDATE thread_items SET completed_at_ms=11 WHERE rollout_ordinal=2")
        check(try evaluate().display == .running,"continue after approval")
        try append(ask("again"))
        let asyncOnly = try evaluate()
        check(asyncOnly.display == .mixed && asyncOnly.counter == "1" && asyncOnly.pendingCount==1,
              "one async question should not freeze an active turn")
        check(asyncOnly.running.first?.waitingLabel?.contains("回执")==true,"explain unacknowledged reply")
        try append(event("compacted",source:"compacted")+reply("again",[0]))
        check(try evaluate().display == .running,"reply delivered after context compaction")
        try append(ask("blocking",async:false))
        check(try evaluate().display == .waiting,"a blocking question still pauses the ring")
        run(history,"UPDATE thread_turns SET status='completed',completed_at=\(unix)")
        check(try evaluate(true).display == .idle,"closed history beats stale event")
        run(history,"INSERT INTO thread_turns VALUES ('\(tid)','\(UUID().uuidString)',2,\(unix),'inProgress',NULL,\(offset));")
        check(try evaluate().display == .running,"never inherit prior turn")
        try fm.removeItem(at:file)
        check(try evaluate().display == .running,"missing stream does not affect count")

        // A resumed thread keeps its public UUID and stores its next turns
        // under a different history key. Reproduce a stale interruption.
        store.close()
        let segment=UUID().uuidString.lowercased()
        let resumed=dir.appendingPathComponent("rollout-test-\(tid)_\(segment).jsonl")
        let location=resumed.path.replacingOccurrences(of:"'",with:"''")
        let recent=unix*1000+341
        run(state,"ALTER TABLE threads ADD COLUMN recency_at_ms INTEGER")
        run(state,"UPDATE threads SET recency_at_ms=\(recent),rollout_path='\(location)'")
        run(history,"""
            UPDATE thread_turns SET status='interrupted',started_at=\(unix-400),completed_at=\(unix-300);
            INSERT INTO thread_turns VALUES ('\(segment)','\(turn)',1,\(unix),'completed',\(unix+30),\(offset));
            """)
        let joined=try evaluate(true).sessions
        check(joined.count==1 && joined.first?.id==tid && joined.first?.status == .completed,
              "the newer indexed segment supersedes a stale interruption even if the file is offloaded")
        check(joined.first?.link?.absoluteString=="codex://threads/"+tid &&
              joined.first?.updated.timeIntervalSince1970==Double(unix+30),"stable deep link and current completion date")
        check(try evaluate().counter=="0","an old open item does not inflate the counter")
        run(history,"UPDATE thread_turns SET status='interrupted' WHERE thread_id='\(segment)'")
        check(try evaluate(true).sessions.first?.status == .interrupted,"a real latest interruption stays interrupted")
        run(history,"UPDATE thread_turns SET status='failed' WHERE thread_id='\(segment)'")
        check(try evaluate(true).sessions.first?.status == .failed,"a real latest error stays failed")
        run(history,"UPDATE thread_turns SET status='inProgress',completed_at=NULL WHERE thread_id='\(segment)'")
        run(history,"INSERT INTO thread_items VALUES ('\(segment)','\(turn)',1,'fileChange',NULL,'{\"status\":\"inProgress\"}');")
        try (old+start+ask("resumed")+receipt("resumed")).write(to:resumed)
        let continued=try evaluate(true)
        check(continued.running.first?.action.label=="正在修改文件" && continued.counter=="1","segment action uses the current index")
        check(continued.display == .mixed && continued.pendingCount==1,"questions on a resumed thread")
        check(try evaluate().liveIDs==Set([tid]),"compact view and navigation keep the public ID")
        run(history,"INSERT INTO thread_items VALUES ('\(segment)','\(turn)',2,'commandExecution',NULL,'{\"status\":\"waitingOnApproval\"}');")
        check(try evaluate().display == .waiting,"segmented approval comes from the right turn")
        run(state,"UPDATE threads SET recency_at_ms=\(recent+2000)")
        check(try evaluate(true).sessions.first?.status == .interrupted,"reject another time")
        // A follow-up changes recency by minutes while the turn keeps its
        // original start. The desktop lists one resumed and one normal chat.
        let catalogURL=home.appendingPathComponent("sqlite/codex.db")
        try fm.createDirectory(at:catalogURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        var catalog:OpaquePointer?
        precondition(sqlite3_open(catalogURL.path,&catalog)==SQLITE_OK)
        defer {sqlite3_close(catalog)}
        let normal=UUID().uuidString.lowercased()
        let later=now.addingTimeInterval(240)
        func liveRows(_ expanded:Bool=false,_ launch:Date?=nil)throws->Activity {
            .ready(try store.read(now:later,desktopLaunch:launch,expanded:expanded))
        }
        run(state,"""
            UPDATE threads SET updated_at=\(unix+238),recency_at_ms=\(recent+179000);
            INSERT INTO threads VALUES ('\(normal)','Demo','/tmp/test',\(unix+232),'Codex Desktop','vscode',
              0,NULL,NULL,NULL,\(recent+232000));
            """)
        run(history,"INSERT INTO thread_turns VALUES ('\(normal)','\(normal)',1,\(unix+231),'inProgress',NULL,NULL)")
        run(catalog,"""
            CREATE TABLE local_thread_catalog_hosts(host_id TEXT PRIMARY KEY,host_kind TEXT);
            INSERT INTO local_thread_catalog_hosts VALUES ('me','local'),('other','ssh');
            CREATE TABLE local_thread_catalog(host_id TEXT,thread_id TEXT,source_kind TEXT,
                thread_source TEXT,missing_candidate INTEGER,display_title TEXT,cwd TEXT,
                source_updated_at REAL,source_recency_at REAL);
            INSERT INTO local_thread_catalog VALUES
              ('me','\(tid)','vscode','user',0,'Demo','/tmp/test',\(unix),\(unix)),
              ('me','\(normal)','vscode','user',0,'Demo','/tmp/test',\(unix),\(unix));
            CREATE TABLE active_chat_turns(thread_id TEXT,observed_at_ms INTEGER);
            INSERT INTO active_chat_turns VALUES ('\(tid)',\((unix+231)*1000)),('\(normal)',\((unix+231)*1000));
            """)
        let both=try liveRows(true)
        check(both.liveIDs==Set([normal,tid]) && both.counter=="2" && both.sessions.count==2,"two running chats, no duplicate local markers")
        check(try liveRows().liveIDs==both.liveIDs,"folded and expanded agree after a follow-up")
        check(both.running.first(where:{$0.id==tid})?.started==now && both.pendingCount==1 && both.display == .mixed,
              "retain the true start and current approval on the resumed row")
        check(both.sessions.last?.link?.absoluteString=="codex://threads/"+tid,"link still uses the original thread")
        run(catalog,"INSERT INTO active_chat_turns VALUES ('\(tid)',\((unix+232)*1000))")
        check(try liveRows().counter=="2","repeated activity for one ID only counts once")
        run(catalog,"DELETE FROM active_chat_turns WHERE thread_id='\(tid)'")
        check(try liveRows().liveIDs==Set([normal]),"never borrow another active chat or retain stale bindings")
        run(catalog,"INSERT INTO active_chat_turns VALUES ('\(tid)',\((unix-120)*1000))")
        check(try liveRows().counter=="1","a marker from a previous turn is not evidence")
        run(catalog,"UPDATE active_chat_turns SET observed_at_ms=\((unix+250)*1000) WHERE thread_id='\(tid)'")
        check(try liveRows().counter=="1","future marker rejected")
        run(catalog,"UPDATE active_chat_turns SET observed_at_ms=\((unix+179)*1000) WHERE thread_id='\(tid)'")
        check(try liveRows(false,now.addingTimeInterval(210)).counter=="1","previous desktop launch cannot corroborate a segment")
        run(catalog,"INSERT INTO local_thread_catalog VALUES ('other','\(tid)','vscode','user',0,'Demo','/tmp/test',\(unix),\(unix))")
        check(try liveRows().liveIDs==Set([normal]),"a host collision makes activity ambiguous")
        run(catalog,"DELETE FROM local_thread_catalog WHERE host_id='other'")
        run(catalog,"UPDATE local_thread_catalog SET missing_candidate=1 WHERE thread_id='\(tid)'")
        check(try liveRows().counter=="1","do not use a removed catalog row")
        run(catalog,"UPDATE local_thread_catalog SET missing_candidate=0")
        run(history,"UPDATE thread_turns SET started_at=\(unix+2) WHERE thread_id='\(tid)'")
        check(try liveRows().counter=="1","compare original start to segment start, not to later recency")
        run(history,"UPDATE thread_turns SET started_at=\(unix-400) WHERE thread_id='\(tid)'")
        run(state,"UPDATE threads SET recency_at_ms=\(recent+221000) WHERE id='\(tid)'")
        check(try liveRows().counter=="2","another follow-up can arrive after the desktop first observed the turn")
        run(history,"UPDATE thread_turns SET status='completed',completed_at=\(unix+239) WHERE thread_id='\(segment)'")
        check(try liveRows().liveIDs==Set([normal]),"terminal state beats a lingering desktop activity entry")
        run(catalog,"DELETE FROM active_chat_turns")
        let finished=try liveRows(true)
        check(finished.sessions.last?.status == .completed && finished.sessions.last?.id==tid,
              "completion after a follow-up remains on the correct segment after activity clears")
        run(history,"UPDATE thread_turns SET status='failed' WHERE thread_id='\(segment)'")
        check(try liveRows(true).sessions.last?.status == .failed,"show actual failure after a follow-up")
        run(history,"UPDATE thread_turns SET status='interrupted' WHERE thread_id='\(segment)'")
        check(try liveRows(true).sessions.last?.updated==now.addingTimeInterval(239),"actual interruption retains its new timestamp")
        run(history,"UPDATE thread_turns SET status='completed',completed_at=\(unix+180) WHERE thread_id='\(segment)'")
        check(try liveRows(true).sessions.last?.status == .interrupted,"a segment ending before recency cannot claim the conversation")
        run(history,"DELETE FROM thread_turns WHERE thread_id='\(normal)'")
        run(state,"DELETE FROM threads WHERE id='\(normal)'")
        run(history,"UPDATE thread_turns SET status='inProgress',completed_at=NULL WHERE thread_id='\(segment)'")
        run(catalog,"INSERT INTO active_chat_turns VALUES ('\(tid)',\((unix+235)*1000))")
        check(try liveRows().counter=="1","resumed chat alone counts after the other one disappears")
        run(catalog,"DELETE FROM active_chat_turns")
        run(state,"UPDATE threads SET recency_at_ms=\(recent),rollout_path='rollout-test-\(turn)_\(segment).jsonl'")
        check(try evaluate(true).sessions.first?.status == .interrupted,"ignore unrelated owner")
        run(state,"UPDATE threads SET rollout_path='\(location)'")
        run(state,"INSERT INTO threads(id,name,archived) VALUES ('\(segment)','Demo',1)")
        check(try evaluate(true).sessions.first?.status == .interrupted,"never borrow a different thread even with an identical title")
        run(state,"DELETE FROM threads WHERE id='\(segment)'")
        run(history,"UPDATE thread_turns SET started_at=\(unix+1),status='completed' WHERE thread_id='\(tid)'")
        check(try evaluate(true).sessions.first?.status == .completed,"preserve newer canonical results")
    }
    static func main() throws {
        protocolChecks()
        ignoreChecks()
        clocks()
        try streams()
        print("PASS \(checks) waiting checks · partial replies · pending approvals · turn isolation · one 5 min nudge")
    }
}
