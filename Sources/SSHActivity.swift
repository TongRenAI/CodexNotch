import Foundation

/// The desktop does not always include SSH work in active_chat_turns.
/// Observe only structured, current-process turn metadata. A separate cursor
/// from the fireworks monitor allows recovery on launch without replaying effects.
final class SSHActivity {
    private struct Event {
        enum Kind:Int { case start, progress, finish }
        let kind:Kind
        let date:Date
        let thread:UUID
        let turn:UUID?
    }
    private let notices:DesktopNotices
    private var process:pid_t?
    private var launched:Date?
    private var previous=Date.distantPast
    private var runs=[UUID:SSHRun]()
    private var closed=[TurnKey:Date]()

    init(notices:DesktopNotices = DesktopNotices()) {self.notices=notices}

    private func parse(_ data:Data)->Event? {
        if let mark=notices.activity(data) {
            return Event(kind:mark.turn == nil ? .start : .progress,date:mark.date,thread:mark.thread,turn:mark.turn)
        }
        guard notices.isTerminal(data.dropFirst(24)),
              let event=notices.parse(String(decoding:data,as:UTF8.self)) else {return nil}
        return Event(kind:.finish,date:event.date,thread:event.key.thread,turn:event.key.turn)
    }

    private func accept(_ event:Event) {
        let id=event.thread
        let current=runs[id]
        if let turn=event.turn,closed[TurnKey(thread:id,turn:turn)] != nil {return}
        if event.kind == .finish,let turn=event.turn {
            closed[TurnKey(thread:id,turn:turn)]=event.date
            guard let current,current.started<=event.date,current.turn==nil || current.turn==turn else {return}
            runs[id]=nil
            return
        }
        if let current,current.observed>=event.date {return}
        if event.kind == .progress,let current,current.turn==nil || current.turn==event.turn {
            runs[id]=SSHRun(started:current.started,observed:event.date,turn:event.turn)
            return
        }
        // Newer turns replace the previous one in the same conversation.
        if let old=current?.turn {closed[TurnKey(thread:id,turn:old)]=event.date}
        runs[id]=SSHRun(started:event.date,observed:event.date,turn:event.turn)
    }

    func poll(now:Date,pid:pid_t?,launch:Date?)->[String:SSHRun] {
        if pid != process || launched != launch || now<previous {
            runs.removeAll()
            closed.removeAll()
            notices.reset()
            process=pid
            launched=launch
        }
        previous=now
        guard let pid,pid>0,let launch,launch<=now.addingTimeInterval(2) else {return [:]}
        let oldest=max(launch.addingTimeInterval(-1),now.addingTimeInterval(-86400))
        let newest=now.addingTimeInterval(2)
        var events=[Event]()
        notices.scan(now:now,pid:pid,launch:launch,prime:true) { data in
            for line in data.split(separator:10) where (96..<2048).contains(line.count) {
                if let event=parse(line),event.date>=oldest,event.date<=newest {events.append(event)}
            }
        }
        // Completion and activity can arrive from different files in one poll.
        events.sort{$0.date==$1.date ? $0.kind.rawValue<$1.kind.rawValue : $0.date<$1.date}
        for event in events {accept(event)}
        let cutoff=now.addingTimeInterval(-SSHRun.freshness)
        closed=closed.filter{$0.value>=cutoff}
        runs=runs.filter{$0.value.observed>=cutoff && $0.value.started>=oldest}
        return Dictionary(uniqueKeysWithValues:runs.map{($0.key.uuidString.lowercased(),$0.value)})
    }
}
