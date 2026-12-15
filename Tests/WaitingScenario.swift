import Foundation

/// The same fixtures drive the live NSPanel and the off-screen preview.
enum WaitingScenario {
    static let timeline:[Double]=[0,1.8,6.6,8.8,11.2,13.6]
    static func state(_ phase:Int)->Readout {
        let start=Date(timeIntervalSince1970:1797300000)
        let now=start.addingTimeInterval([0,1,6,301,303][phase])
        var sessions=(0..<(phase<2 ? 1:3)).map {
            Session(id:"demo-\($0)",name:"演示会话",project:"",started:start,updated:now)
        }
        if (1...3).contains(phase) {
            sessions[0].pending=[WaitRequest(kind:.input,id:"ask",since:start.addingTimeInterval(1))]
        }
        return Readout(activity:.ready(sessions),weekly:Weekly(remaining:76,resets:nil,checked:now),now:now)
    }
}
