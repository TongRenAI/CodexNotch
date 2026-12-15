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
        check(snapshot.running.first?.pending.count==2 && snapshot.running.first?.waitingLabel=="等待输入和审批","dedup sources, open item survives >32 later rows")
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
        clocks()
        try streams()
        print("PASS \(checks) waiting checks · partial replies · pending approvals · turn isolation · one 5 min nudge")
    }
}
