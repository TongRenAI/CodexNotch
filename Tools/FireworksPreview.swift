import Foundation
import Metal
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

@main struct FireworksPreview {
    enum Failure: Error { case usage, render, image, movie }
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 3 else { throw Failure.usage }
        let renderer = try FireworkRenderer(resources:URL(fileURLWithPath:args[1]))
        let destination = URL(fileURLWithPath:args[2],isDirectory:true)
        try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
        let effect = CompletionEffect.scenes.first { args.contains("--"+$0.rawValue) } ?? .fireworks
        let movie = args.contains("--movie")
        let spatial = effect.usesDepth
        let posterTime: Double
        switch effect {
        case .fireworks: posterTime = 6.66
        case .orbit: posterTime = 4.64
        case .thunder: posterTime = 3.20
        case .landscape: posterTime = 4.64
        case .rainbow: posterTime = 6.20
        default: posterTime = 3.54
        }
        let width = args.contains("--portrait") ? 800 : 1280, height = args.contains("--portrait") ? 1200 : 832
        print("Metal \(renderer.device.name)  sparks \(renderer.count)  \(width)×\(height)")
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
        desc.storageMode = .shared
        desc.usage = [.renderTarget]
        guard let target = renderer.device.makeTexture(descriptor:desc) else { throw Failure.render }
        let length = width*height*4
        let data = UnsafeMutableRawPointer.allocate(byteCount:length,alignment:64)
        defer { data.deallocate() }
        let cs = CGColorSpace(name:CGColorSpace.sRGB)!
        let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        var frames = 0, maxGPU = 0.0, gpuTotal = 0.0
        var peakCover = 0.0, peakOpaque = 0.0
        func render(_ t: Double) throws -> CGImage {
            guard let command = renderer.render(to:target,at:t,effect:effect) else { throw Failure.render }
            command.waitUntilCompleted()
            guard command.status == .completed else { throw command.error ?? Failure.render }
            let gpu = (command.gpuEndTime-command.gpuStartTime)*1000
            frames += 1
            maxGPU = max(maxGPU,gpu)
            gpuTotal += gpu
            target.getBytes(data,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
            let bytes = data.assumingMemoryBound(to:UInt8.self)
            if t == 0 || t == 8 {
                precondition((0..<length).allSatisfy { bytes[$0] == 0 }, "Edge frames must be transparent")
            } else {
                // Low-alpha wisps of mist may cover more pixels than a solid petal.
                // Bound both the effective opacity and area of opaque shapes.
                var lit = 0, opaque = 0, opacity = 0
                for i in stride(from:3,to:length,by:4) {
                    let a = Int(bytes[i])
                    opacity += a
                    if a > 0 { lit += 1 }
                    if a > 217 { opaque += 1 }
                }
                let pixels = width*height, cover = Double(opacity)/Double(pixels*255)
                peakCover = max(peakCover,cover)
                peakOpaque = max(peakOpaque,Double(opaque)/Double(pixels))
                let blank = lit == 0 && (effect == .fireworks || (t >= 0.3 && t <= 7.9))
                if blank || cover >= 0.32 || opaque >= pixels/4 || (!spatial && lit >= pixels*2/3) {
                    print("FAIL transparency \(effect.rawValue) at \(t), lit \(lit), cover \(cover), opaque \(opaque)/\(pixels)")
                    exit(2)
                }
            }
            guard let buffer = CGContext(data:data,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                                         space:cs,bitmapInfo:bitmap), let result = buffer.makeImage() else { throw Failure.image }
            return result
        }
        func compose(_ image: CGImage, _ light: Bool, _ ref: UnsafeMutableRawPointer?, _ row: Int) throws -> CGContext {
            guard let context = CGContext(data:ref,width:width,height:height,bitsPerComponent:8,
                                          bytesPerRow:row,space:cs,bitmapInfo:bitmap) else { throw Failure.image }
            let rect = CGRect(x:0,y:0,width:width,height:height)
            context.setFillColor(light ? CGColor(srgbRed:0.96,green:0.965,blue:0.975,alpha:1)
                : CGColor(srgbRed:0.033,green:0.046,blue:0.083,alpha:1))
            context.fill(rect)
            context.draw(image,in:rect)
            return context
        }
        func png(_ image: CGImage,_ name: String) throws {
            let path = destination.appendingPathComponent(name+".png")
            guard let out = CGImageDestinationCreateWithURL(path as CFURL,UTType.png.identifier as CFString,1,nil) else { throw Failure.image }
            CGImageDestinationAddImage(out,image,nil)
            guard CGImageDestinationFinalize(out) else { throw Failure.image }
        }
        _ = try render(0)
        _ = try render(8.0)
        for t in [0.64,1.80,2.41,3.20,3.54,4.12,4.64,5.21,5.88,6.20,6.66,7.14,7.75] {
            try autoreleasepool {
                let image = try render(t)
                let name = String(format:"frame-%.2f",t)
                try png(try compose(image,false,nil,width*4).makeImage()!,name)
                if t == posterTime {
                    try png(try compose(image,true,nil,width*4).makeImage()!,"light")
                    try png(image,"overlay")
                }
            }
        }
        if args.contains("--thumbnail") {
            let frame = try render(posterTime)
            let thumbW = 336, thumbH = 192
            guard let crop = CGContext(data:nil,width:thumbW,height:thumbH,bitsPerComponent:8,bytesPerRow:0,
                space:cs,bitmapInfo:bitmap) else { throw Failure.image }
            crop.setFillColor(CGColor(srgbRed:0.028,green:0.048,blue:0.093,alpha:1))
            crop.fill(CGRect(x:0,y:0,width:thumbW,height:thumbH))
            crop.interpolationQuality = .high
            let aspect = CGFloat(height)/CGFloat(width)
            let span:CGFloat = effect == .orbit ? 443 : (CompletionEffect.flowers.contains(effect) ? 390 : 350)
            crop.draw(frame,in:CGRect(x:(CGFloat(thumbW)-span)/2,
                    y:(CGFloat(thumbH)-span*aspect)/2+(effect == .aurora ? -13 : (spatial ? 19 : 6)),width:span,height:span*aspect))
            try png(crop.makeImage()!,effect.rawValue)
        }
        if movie {
            let url = destination.appendingPathComponent(effect.rawValue+".mp4")
            let writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
            let fps: Int32 = 60
            let video = AVAssetWriterInput(mediaType:.video,outputSettings:[
                AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,
                AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:12500000,
                                                AVVideoExpectedSourceFrameRateKey:Int(fps),
                                                AVVideoMaxKeyFrameIntervalKey:Int(fps)]])
            let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:video,sourcePixelBufferAttributes:[
                kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
                kCVPixelBufferCGImageCompatibilityKey as String:true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
            guard writer.canAdd(video) else { throw Failure.movie }
            writer.add(video)
            guard writer.startWriting() else { throw writer.error ?? Failure.movie }
            writer.startSession(atSourceTime:.zero)
            let frameCount = Int(FireworkScene.duration)*Int(fps)
            for i in 0..<frameCount {
                try autoreleasepool {
                    let image = try render(Double(i)/Double(fps))
                    let deadline = Date().addingTimeInterval(5)
                    while !video.isReadyForMoreMediaData {
                        guard writer.status == .writing && Date() < deadline else { throw writer.error ?? Failure.movie }
                        Thread.sleep(forTimeInterval:0.001)
                    }
                    var ref: CVPixelBuffer?
                    guard let pool = adapter.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil,pool,&ref) == kCVReturnSuccess,
                          let buf = ref else { throw Failure.movie }
                    CVPixelBufferLockBaseAddress(buf,[])
                    do {
                        defer { CVPixelBufferUnlockBaseAddress(buf,[]) }
                        let canvas = try compose(image,false,CVPixelBufferGetBaseAddress(buf),CVPixelBufferGetBytesPerRow(buf))
                        canvas.flush()
                    }
                    guard adapter.append(buf,withPresentationTime:CMTime(value:Int64(i),timescale:fps))
                    else { throw writer.error ?? Failure.movie }
                }
            }
            video.markAsFinished()
            writer.endSession(atSourceTime:CMTime(value:Int64(frameCount),timescale:fps))
            let done = DispatchSemaphore(value:0)
            writer.finishWriting { done.signal() }
            guard done.wait(timeout:.now()+20) == .success && writer.status == .completed else { throw writer.error ?? Failure.movie }
            print("movie \(frameCount) frames")
        }
        print(String(format:"peak overall alpha %.3f, opaque share %.3f",peakCover,peakOpaque))
        print(String(format:"rendered %d  mean GPU %.3f ms  max %.3f ms",frames,gpuTotal/Double(frames),maxGPU))
    }
}
