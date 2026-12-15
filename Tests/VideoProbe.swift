import AVFoundation
import Foundation

/// Full decode. Avoid using nominal frame rate or headers as playback proof.
@main struct VideoProbe {
    static func main() async throws {
        for item in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath:item)
            let lights = url.lastPathComponent == "lights.mp4"
            let indicator = lights || ["indicators.mp4","waiting.mp4"].contains(url.lastPathComponent)
            let comparison = url.lastPathComponent == "effects.mp4"
            let width = indicator ? 1200:(comparison ? 1920:1280)
            let height = indicator ? 426:(comparison ? 1080:832)
            let expected = lights ? 960:(indicator ? 816:480)
            let asset = AVURLAsset(url:url)
            let track = try await asset.loadTracks(withMediaType:.video).first!
            let duration = try await asset.load(.duration)
            let reader = try AVAssetReader(asset:asset)
            let output = AVAssetReaderTrackOutput(track:track,outputSettings:[
                kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
            output.alwaysCopiesSampleData = false
            reader.add(output)
            precondition(reader.startReading())
            var count = 0
            var distinct = Set<Int>()
            while let sample = output.copyNextSampleBuffer() {
                let stamp = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                precondition(abs(stamp-Double(count)/60)<0.001)
                let image = CMSampleBufferGetImageBuffer(sample)!
                precondition(CVPixelBufferGetWidth(image)==width && CVPixelBufferGetHeight(image)==height)
                if count%12==0 {
                    CVPixelBufferLockBaseAddress(image,.readOnly)
                    let ptr = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to:UInt8.self)
                    let row = CVPixelBufferGetBytesPerRow(image)
                    var signature = 0
                    for y in stride(from:8,to:height,by:16) {
                        for x in stride(from:8,to:width,by:16) {
                            signature = signature &* 23 &+ Int(ptr[y*row+x*4+1])
                        }
                    }
                    distinct.insert(signature)
                    CVPixelBufferUnlockBaseAddress(image,.readOnly)
                }
                count += 1
            }
            precondition(reader.status == .completed && count == expected && abs(duration.seconds-Double(expected)/60)<0.001 && distinct.count>30)
            print("PASS \(url.lastPathComponent) \(duration.seconds) seconds · \(count) frames · \(distinct.count) distinct samples")
        }
    }
}
