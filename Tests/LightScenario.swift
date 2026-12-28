import Foundation

/// Six phases share the real render model. Only the long, quiet wait is skipped.
enum LightScenario {
    static let timeline:[Double]=[0,1.5,4.7,7.7,10.85,14.05,16]
    static let reference=Date(timeIntervalSince1970:1797300000)
    static let post:ResetPost={
        let stamp=reference.addingTimeInterval(-15*60)
        let number=(UInt64(stamp.timeIntervalSince1970*1000)-1288834974657)<<22
        return ResetPost(id:String(number),link:"https://x.com/thsottiaux/status/\(number)",
                         date:stamp,text:"Reset in 30 minutes.")!
    }()
    static func model(_ phase:Int)->(Readout,ReminderPresentation) {
        let start=reference
        let now=start.addingTimeInterval([0,1.5,4.7,7.7,1802,1806][phase])
        let week=Weekly(remaining:74,resets:nil,checked:now)
        var task=Session(id:"task",name:"演示任务",project:"demo",started:start,updated:now,
                         status:phase<3 ? .running:.completed,readMarker:.read)
        if phase==2 {task.pending=[WaitRequest(kind:.input,id:"question",since:now)]}
        let done=Session(id:"other",name:"演示会话",project:"demo",started:start,updated:start,
                         status:.completed,readMarker:(1...4).contains(phase) ? .unread:.read)
        let state=Readout(activity:.ready([task,done]),weekly:week,now:now)
        var settings=ReminderPresentation()
        settings.newsAlerts=true
        if phase>0 {settings.latest=post}
        if phase>=2 {settings.receipts=NewsReceipts(ids:[post.id])}
        // During phase 3 a card reaches three days, while the post is still valid.
        let expiry=start.addingTimeInterval(3*86400+6)
        let cards=phase>=3 ? [ResetCard(key:"sample",expires:expiry)]:[]
        settings.snapshot=QuotaSnapshot(scope:"demo",checked:now,weekly:week,cards:cards,shared:false)
        return (state,settings)
    }
}
