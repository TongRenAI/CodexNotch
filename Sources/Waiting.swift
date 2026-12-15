import Foundation
import Darwin

/// A live turn can post a question, receive an immediate delivery receipt and
/// continue producing other items while its user reply is still outstanding.
/// Keep opaque IDs, question indexes and dates only. Never infer a request from
/// the contents of a regular chat message, a command or an elapsed duration.
struct TurnRequests {
    private struct Entry {
        let signal:WaitRequest
        let asynchronous:Bool
        var remaining:Set<Int>
    }
    let thread:String
    let turn:String
    private var requests=[String:Entry]()
    private(set) var started=false
    private(set) var ended=false
    init(thread:String,turn:String) {
        self.thread=thread
        self.turn=turn
    }
    var pending:[WaitRequest] {
        guard started && !ended else {return []}
        return requests.values.map(\.signal).sorted{$0.id<$1.id}
    }

    private typealias Fields=[String:Any]
    private static let replyStart="<send_user_message_question_reply>"
    private static let replyEnd="</send_user_message_question_reply>"
    private static let questionMarker=Data("request_user_input".utf8)
    private static let replyMarker=Data(replyStart.utf8)
    private static func identifier(_ value:Any?)->String? {
        if let number=value as? NSNumber,CFGetTypeID(number) != CFBooleanGetTypeID(),
           let n=Int64(number.stringValue),n>=0 {return "numeric:"+String(n)}
        guard let text=value as? String,(1...196).contains(text.utf8.count),
              text.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                 (97...122).contains($0) || $0==45 || $0==95 || $0==46 || $0==58 }) else {return nil}
        return text
    }
    private static func fields(_ text:String)->Fields? {
        try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? Fields
    }
    private mutating func add(_ id:String,_ kind:WaitRequest.Kind,at date:Date,
                              count:Int=1,async:Bool=false) {
        guard (1...128).contains(count),requests.count<128,requests[id]==nil else {return}
        requests[id]=Entry(signal:WaitRequest(kind:kind,id:turn+"/"+id,since:date,nonblocking:async),
                           asynchronous:async,remaining:Set(0..<count))
    }
    private mutating func reply(_ payload:Fields) {
        guard payload["role"] as? String=="user",let parts=payload["content"] as? [Fields] else {return}
        for part in parts where part["type"] as? String=="input_text" {
            guard let text=(part["text"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),
                  text.hasPrefix(Self.replyStart),text.hasSuffix(Self.replyEnd) else {continue}
            let inside=text.dropFirst(Self.replyStart.count).dropLast(Self.replyEnd.count)
            guard let items=(try? JSONSerialization.jsonObject(with:Data(inside.utf8))) as? [Fields] else {continue}
            for item in items {
                guard let token=item["questionItemId"] as? String,token.utf8.count<384,
                      let key=(try? JSONSerialization.jsonObject(with:Data(token.utf8))) as? [Any],key.count==3,
                      key[0] as? String=="request_user_input_async",let id=Self.identifier(key[1]),
                      let index=key[2] as? Int,requests[id]?.asynchronous==true else {continue}
                requests[id]?.remaining.remove(index)
                if requests[id]?.remaining.isEmpty==true {requests.removeValue(forKey:id)}
            }
        }
    }

    /// Only the indexed turn's exact task_started boundary can open this stream.
    mutating func accept(_ data:Data,iso:ISO8601DateFormatter,now:Date) {
        if ended || data.count>262144 {return}
        let header=String(decoding:data.prefix(198),as:UTF8.self)
        guard header.contains("event_msg") || header.contains("response_item") else {return}
        if header.contains("response_item") {
            if header.contains("\"function_call\"") {
                // Opaque metadata may precede the tool name by several KB.
                // Search the bounded record, then verify its actual name below.
                guard data.range(of:Self.questionMarker) != nil else {return}
            } else if header.contains("\"function_call_output\"") {
                if requests.isEmpty {return}
            } else if header.contains("\"message\"") {
                guard !requests.isEmpty, data.range(of:Self.replyMarker) != nil else {return}
            } else {return}
        } else if !header.contains("task_") && !header.contains("turn_aborted") &&
                    !header.contains("approval") && !header.contains("permissions") &&
                    !header.contains("user_input") && !header.contains("exec_command_") &&
                    !header.contains("patch_apply_") && !header.contains("request_resolved") {return}
        guard let outer=(try? JSONSerialization.jsonObject(with:data)) as? Fields,
              let source=outer["type"] as? String,let payload=outer["payload"] as? Fields,
              let type=payload["type"] as? String else {return}
        if source=="event_msg",type=="task_started" {
            if started || payload["turn_id"] as? String != turn {ended=true;requests.removeAll();return}
            started=true
            return
        }
        guard started else {return}
        let meta=payload["internal_chat_message_metadata_passthrough"] as? Fields
        if let owner=(payload["turn_id"] ?? meta?["turn_id"]) as? String,owner != turn {return}
        if let owner=payload["thread_id"] as? String,owner != thread {return}
        let date=(outer["timestamp"] as? String).flatMap{iso.date(from:$0)} ?? now
        let id=Self.identifier(payload["call_id"] ?? payload["request_id"])
        if source=="event_msg" {
            if ["task_complete","turn_aborted","task_aborted"].contains(type) {
                ended=true
                requests.removeAll()
                return
            }
            guard let id else {return}
            switch type {
            case "request_user_input":add(id,.input,at:date)
            case "exec_approval_request","apply_patch_approval_request","request_permissions":
                guard payload["auto_review"] as? Bool != true,
                      payload["approvals_reviewer"] as? String != "auto_review" else {return}
                add(id,.approval,at:date)
            case "request_user_input_response","exec_approval_decision","apply_patch_approval_decision",
                 "request_permissions_response","exec_approval_response","apply_patch_approval_response",
                 "server_request_resolved":
                requests.removeValue(forKey:id)
            case "exec_command_begin","exec_command_end","patch_apply_begin","patch_apply_end":
                // A running command is no longer waiting for approval. It can
                // take a long time to finish, so handle the start event too.
                if requests[id]?.signal.kind == .approval {requests.removeValue(forKey:id)}
            default:break
            }
            return
        }
        guard source=="response_item" else {return}
        if type=="message" {reply(payload);return}
        guard let id else {return}
        switch type {
        case "function_call":
            guard let name=payload["name"] as? String,
                  name=="request_user_input_async" || name=="request_user_input",
                  !["failed","cancelled","canceled"].contains(payload["status"] as? String ?? ""),
                  let args=payload["arguments"] as? String,
                  let questions=Self.fields(args)?["questions"] as? [Fields] else {return}
            add(id,.input,at:date,count:questions.count,async:name=="request_user_input_async")
        case "function_call_output":
            guard let entry=requests[id] else {return}
            if entry.asynchronous,let output=payload["output"] as? String,
               Self.fields(output)?["accepted"] as? Bool==true {return}
            requests.removeValue(forKey:id)
        default:break
        }
    }
}

/// Read bounded deltas on the same serial queue as SessionStore, after the
/// SQLite cursor is closed. A cursor never holds a raw line between reads.
final class WaitingStream {
    struct Source {
        let path:String
        let turn:String
        let offset:Int64
        var segment:String? = nil
    }
    private struct Cursor {
        let inode:ino_t
        let start:Int64
        var length:Int64
        var modified:timespec
        var next:Int64
        var skipping=false
        var stream:TurnRequests
        var visible=[WaitRequest]()
    }
    private let sessions:URL
    private var cursors=[String:Cursor]()
    private let iso:ISO8601DateFormatter = {
        let f=ISO8601DateFormatter()
        f.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        return f
    }()
    init(home:URL) {
        sessions=home.resolvingSymlinksInPath().appendingPathComponent("sessions",isDirectory:true)
    }
    func retain(_ threads:Set<String>) {cursors=cursors.filter{threads.contains($0.key)}}

    func read(_ source:Source,thread:String,now:Date)->[WaitRequest] {
        guard source.offset>=0,UUID(uuidString:thread) != nil,UUID(uuidString:source.turn) != nil,
              source.path.hasPrefix("/"),source.path.utf8.count<4096,
              !source.path.utf8.contains(0) else {return []}
        let url=URL(fileURLWithPath:source.path)
        let name=url.lastPathComponent
        let root=sessions.path+"/"
        let physical=url.deletingLastPathComponent().resolvingSymlinksInPath().path+"/"
        if let segment=source.segment, UUID(uuidString:segment)==nil || segment==thread {return []}
        let owner=thread+(source.segment.map{"_"+$0} ?? "")
        guard name.hasPrefix("rollout-"),name.hasSuffix("-"+owner+".jsonl"),physical.hasPrefix(root) else {return []}
        let parts=physical.dropFirst(root.count).split(separator:"/")
        guard parts.count==3,parts.map(\.count)==[4,2,2],parts.allSatisfy({$0.utf8.allSatisfy{(48...57).contains($0)}})
        else {return []}
        let fd=open(physical+name,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return []}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? file.close()}
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_uid==getuid(),meta.st_mode & S_IFMT == S_IFREG,
              meta.st_size>=source.offset else {cursors.removeValue(forKey:thread);return []}
        var current=Cursor(inode:meta.st_ino,start:source.offset,length:meta.st_size,
                           modified:meta.st_mtimespec,next:source.offset,
                           stream:TurnRequests(thread:thread,turn:source.turn))
        // Rewind a rewritten file even when a replacement has exactly the
        // same byte count. Normal appends continue at the previous offset.
        if let prior=cursors[thread],prior.inode==meta.st_ino,prior.start==source.offset,
           prior.stream.turn==source.turn,prior.length<=meta.st_size,
           prior.length<meta.st_size || (prior.modified.tv_sec==meta.st_mtimespec.tv_sec &&
                                         prior.modified.tv_nsec==meta.st_mtimespec.tv_nsec) {
            current=prior
            current.length=meta.st_size
            current.modified=meta.st_mtimespec
        }
        if current.next==meta.st_size && current.stream.started {return current.visible}
        guard (try? file.seek(toOffset:UInt64(current.next))) != nil else {return []}
        let count=Int(min(meta.st_size-current.next,4194304))
        guard count>0,let data=try? file.read(upToCount:count) else {return []}
        let end=current.next+Int64(data.count)
        var index=data.startIndex
        while index<data.endIndex,let newline=data[index...].firstIndex(of:10) {
            if !current.skipping,newline-index<=262144 {
                current.stream.accept(data[index..<newline],iso:iso,now:now)
            }
            current.skipping=false
            index=newline+1
        }
        // Retry incomplete writes on the next poll, dropping only oversized
        // records. Backlogs must catch up before an old question can surface.
        if current.skipping || data.endIndex-index>262144 {
            current.skipping=true
            index=data.endIndex
        }
        current.next+=Int64(index-data.startIndex)
        if end==meta.st_size {current.visible=current.stream.pending}
        cursors[thread]=current
        return current.visible
    }
}
