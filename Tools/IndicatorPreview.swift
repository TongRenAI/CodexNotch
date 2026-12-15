import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Replays colours, rotation and independent hints from the real presentation layers.
/// All names, counts, dates and message events in this small demo are fixtures.
@main struct IndicatorPreview {
    struct Sample {
        let phase:Int
        let t:Double
        let l:Double
        let r:Double
        let cue:QuotaCue?,blue:NSColor
        let angle:CGFloat
        let opacity:CGFloat,arc:NSColor
        let lamp:MessageLight.Sample,post:MessageLight.Sample
    }
    enum Failure:Error {case usage,video,render}
    static let width=1200, height=426
    static let waiting=CommandLine.arguments.last=="--waiting"
    static let lights=CommandLine.arguments.last=="--lights"
    static let timeline:[Double] = lights ? LightScenario.timeline:(waiting ? WaitingScenario.timeline:[0,3.6,7.2,9.9,12.6,13.6])
    static let titles:[String] = {
        if lights {return ["任务运行中","新消息到了","需要回复，还有未读会话","任务已结束，仍有未读","30 分钟还没查看","会话已全部读完"]}
        if waiting {return ["正在运行","需要你回复","3 个会话中，1 个等你回复","等待已满 5 分钟","已回复，3 个会话继续运行"]}
        return ["任务运行中","新增可用重置卡","任务已完成","未读已满 30 分钟","全部已读"]
    }()
    static let notes:[String] = {
        if lights {
            return ["亮弧带着 7 段虚线转动，首尾留空 1/16 圈","左边蓝灯提示重置消息，右边金灯扩散三圈",
                    "橙环静止，金灯呼吸。左侧蓝点已读变空心","左边红点提示卡快到期，空心蓝点仍保留",
                    "右侧金灯再扩散三圈，左侧预告已过期","金灯渐隐，左边的重置卡提醒继续保留"]
        }
        if waiting {return ["蓝色数字呼吸，蓝环转动","橙色数字快闪三次后慢呼吸，外圈静止",
                            "橙色数字提醒你处理，蓝环表示另两个仍在运行","数字再快闪三次，此后只保留慢呼吸","数字恢复蓝色，外圈继续转动"]}
        return ["左侧保持静止，右侧蓝环转动、数字呼吸","绿点随左侧轻闪三次，右侧继续转动","金色 0 保持静止，金灯扩散三圈后持续呼吸","金灯再扩散三圈，数字保持静止","金灯渐隐，灰色 0 保持静止"]
    }()
    static let tints:[NSColor] = {
        if lights {return [Ink.sky,Ink.unread,Ink.waiting,Ink.unread,Ink.unread,Ink.soft]}
        if waiting {return [Ink.sky,Ink.waiting,Ink.waiting,Ink.waiting,Ink.sky]}
        return [Ink.sky,Ink.mint,Ink.unread,Ink.unread,Ink.soft]
    }()
    static let layout=Placement.make(screen:NSRect(x:0,y:0,width:1512,height:982),
        visible:NSRect(x:0,y:0,width:1512,height:950),left:NSRect(x:0,y:950,width:665,height:32),
        right:NSRect(x:850,y:950,width:662,height:32),safe:32)
    static func draw(_ sample:Sample, at time:Double, island:IslandView, context c:CGContext, sessions:Int=1) {
        let phase=sample.phase
        let now=Date(timeIntervalSince1970:1797300000)
        let item=Session(id:"example",name:"演示会话",project:"",started:now,updated:now,
            status:phase<2 ? .running:.completed,readMarker:phase==2 || phase==3 ? .unread:.read)
        var model=waiting ? WaitingScenario.state(phase):Readout(activity:.ready(Array(repeating:item,count:sessions)),weekly:Weekly(remaining:76,resets:nil,checked:now),now:now)
        if lights {
            let data=LightScenario.model(phase)
            model=data.0
            island.preferences=data.1
        }
        island.render(model,at:layout,page:.folded)
        if !lights {island.left.attention=sample.cue}
        c.saveGState()
        c.translateBy(x:0,y:CGFloat(height))
        c.scaleBy(x:3,y:-3)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:true)
        let full=NSRect(x:0,y:0,width:400,height:142)
        NSGradient(colors:[NSColor(rgb:0x283F55),NSColor(rgb:0x131F33),NSColor(rgb:0x0D1523)])?.draw(in:full,angle:90)
        Ink.box(NSRect(x:0,y:0,width:400,height:32),0,NSColor.white.withAlphaComponent(0.13))
        c.saveGState()
        c.translateBy(x:(400-layout.width)/2,y:0)
        island.draw(island.bounds)
        for wing in [island.left,island.right] {
            c.saveGState()
            c.translateBy(x:wing.frame.minX,y:0)
            c.setAlpha(wing===island.left ? sample.l:sample.r)
            c.beginTransparencyLayer(auxiliaryInfo:nil)
            if model.activity.display != .idle && wing===island.right {
                wing.drawStatic(tint:sample.blue,angle:model.activity.display.spinning ? sample.angle:nil,
                                arcTint:sample.arc,digitOpacity:sample.opacity,light:sample.lamp)
            } else {
                wing.drawStatic(light:wing === island.right ? sample.lamp:sample.post)
                if wing === island.right && wing.messageKind==nil && sample.lamp.opacity>0 {
                    MessageLight.draw(.unread,at:wing.lightPosition,sample:sample.lamp)
                }
            }
            c.endTransparencyLayer()
            c.restoreGState()
        }
        c.restoreGState()
        let tint=tints[phase]
        Ink.text(titles[phase],NSRect(x:0,y:45,width:400,height:27),Ink.type(16,.semibold),Ink.white,.center)
        Ink.text(notes[phase],NSRect(x:0,y:73,width:400,height:24),Ink.type(12,.medium),tint,.center)
        for i in titles.indices {
            let x=CGFloat(200)-CGFloat(titles.count*37-5)/2+CGFloat(i*37)
            let track=NSRect(x:x,y:108,width:32,height:2.3)
            Ink.box(track,1.15,Ink.white.withAlphaComponent(0.15))
            let fraction=max(0,min(1,(time-timeline[i])/(timeline[i+1]-timeline[i])))
            if fraction>0 {
                Ink.box(NSRect(x:x,y:108,width:32*fraction,height:2.3),1.15,tints[i].withAlphaComponent(i==phase ? 1.0:0.68))
            }
        }
        Ink.text("Codex 刘海   ·   动效演示   ·   已跳过等待时间",NSRect(x:0,y:116,width:400,height:19),
                 Ink.type(9,.regular),Ink.white.withAlphaComponent(0.60),.center)
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
    }
    static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let args=CommandLine.arguments
        guard args.count==(waiting || lights ? 4:3) else { throw Failure.usage }
        let lines=try String(contentsOfFile:args[1],encoding:.utf8).split(separator:"\n")
        let series=lines.map { row -> Sample in
            let v=row.split(separator:",").map { Double($0)! }
            func dot(_ i:Int)->MessageLight.Sample {
                MessageLight.Sample(intensity:v[i],waveScale:v[i+1],waveOpacity:v[i+2],opacity:v[i+3])
            }
            return Sample(phase:Int(v[0]),t:v[1],l:v[2],r:v[3],
                          cue:QuotaCue(rawValue:Int(v[4])),
                          blue:NSColor(srgbRed:v[5],green:v[6],blue:v[7],alpha:1),angle:v[8],
                          opacity:v[9],arc:NSColor(srgbRed:v[10],green:v[11],blue:v[12],alpha:1),lamp:dot(13),post:dot(17))
        }
        let dir=URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let url=dir.appendingPathComponent(lights ? "lights.mp4":(waiting ? "waiting.mp4":"indicators.mp4"))
        let writer=try AVAssetWriter(outputURL:url,fileType:.mp4)
        let video=AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:4_300_000,AVVideoExpectedSourceFrameRateKey:60]])
        let adapter=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:video,sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
        guard writer.canAdd(video) else {throw Failure.video}
        writer.add(video)
        guard writer.startWriting() else { throw writer.error ?? Failure.video }
        writer.startSession(atSourceTime:.zero)
        let color=CGColorSpace(name:CGColorSpace.sRGB)!
        let bitmap=CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue
        let island=IslandView(frame:NSRect(x:0,y:0,width:layout.width,height:layout.height))
        if !waiting && !lights {
            // Use the same drawing path and timestamps for the two overview strips.
            func strip(_ name:String,_ poses:[(Double,Int)],_ crop:CGRect) throws {
                let w=Int(crop.width),h=Int(crop.height)
                guard let all=CGContext(data:nil,width:w,height:h*poses.count,bitsPerComponent:8,bytesPerRow:0,
                                        space:color,bitmapInfo:bitmap) else {throw Failure.render}
                for (i,pose) in poses.enumerated() {
                    guard let frame=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                              space:color,bitmapInfo:bitmap) else {throw Failure.render}
                    let part=series.last(where:{$0.t<=pose.0}) ?? series[0]
                    draw(part,at:pose.0,island:island,context:frame,sessions:pose.1)
                    guard let image=frame.makeImage()?.cropping(to:crop) else {throw Failure.render}
                    all.draw(image,in:CGRect(x:0,y:(poses.count-i-1)*h,width:w,height:h))
                }
                let url=dir.appendingPathComponent(name+".png")
                guard let target=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil),
                      let still=all.makeImage() else {throw Failure.render}
                CGImageDestinationAddImage(target,still,nil)
                guard CGImageDestinationFinalize(target) else {throw Failure.render}
            }
            try strip("indicator-counts",[(0,1),(0,12),(0,100)],CGRect(x:90,y:0,width:1020,height:118))
            try strip("indicator-phases",[(0,1),(1.8,1)],CGRect(x:0,y:0,width:width,height:height))
        }
        // Still proofs of digit margins and the narrowest running mask.
        for n in (waiting || lights ? []:[1,12,100]) {
            guard let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                              space:color,bitmapInfo:bitmap) else {throw Failure.render}
            draw(series[0],at:0,island:island,context:ctx,sessions:n)
            let path=dir.appendingPathComponent("count-\(n).png")
            guard let out=CGImageDestinationCreateWithURL(path as CFURL,UTType.png.identifier as CFString,1,nil),
                  let image=ctx.makeImage()?.cropping(to:CGRect(x:90,y:0,width:1020,height:118)) else {throw Failure.render}
            CGImageDestinationAddImage(out,image,nil)
            guard CGImageDestinationFinalize(out) else {throw Failure.render}
        }
        let count=Int(timeline.last!*60)
        var index=0
        for i in 0..<count {
            try autoreleasepool {
                let t=Double(i)/60
                while index+1<series.count && series[index+1].t<=t {index+=1}
                let deadline=Date(timeIntervalSinceNow:5)
                while !video.isReadyForMoreMediaData {
                    guard Date()<deadline && writer.status == .writing else {throw Failure.video}
                    Thread.sleep(forTimeInterval:0.001)
                }
                var ref:CVPixelBuffer?
                guard let pool=adapter.pixelBufferPool,
                      CVPixelBufferPoolCreatePixelBuffer(nil,pool,&ref)==kCVReturnSuccess, let buf=ref else {throw Failure.video}
                CVPixelBufferLockBaseAddress(buf,[])
                do {
                    defer { CVPixelBufferUnlockBaseAddress(buf,[]) }
                    guard let c=CGContext(data:CVPixelBufferGetBaseAddress(buf),width:width,height:height,
                        bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:color,bitmapInfo:bitmap)
                    else {throw Failure.render}
                    draw(series[index],at:t,island:island,context:c)
                    c.flush()
                    let stills = lights ? [0,30,70,112,166,201,251,317,389,485,615,680,720,799,850,911]:
                        (waiting ? [0,121,205,328,421,512,582,644,734]:[0,27,54,81,108,260,450,548,773])
                    if stills.contains(i) {
                        let imageURL=dir.appendingPathComponent((lights ? "lights-":(waiting ? "wait-":"sample-"))+"\(i).png")
                        guard let out=CGImageDestinationCreateWithURL(imageURL as CFURL,UTType.png.identifier as CFString,1,nil),
                              let image=c.makeImage() else {throw Failure.render}
                        CGImageDestinationAddImage(out,image,nil)
                        guard CGImageDestinationFinalize(out) else {throw Failure.render}
                    }
                }
                guard adapter.append(buf,withPresentationTime:CMTime(value:CMTimeValue(i),timescale:60))
                else {throw writer.error ?? Failure.video}
            }
        }
        video.markAsFinished()
        writer.endSession(atSourceTime:CMTime(value:CMTimeValue(count),timescale:60))
        let finished=DispatchSemaphore(value:0)
        writer.finishWriting {finished.signal()}
        guard finished.wait(timeout:.now()+20) == .success && writer.status == .completed
        else {throw writer.error ?? Failure.video}
        print("PASS \(count) frames replayed from \(series.count) native samples")
    }
}
