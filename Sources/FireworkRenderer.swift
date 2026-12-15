import Foundation
import Metal
import QuartzCore
import CoreGraphics

/// One immutable particle buffer and one set of render pipelines for all displays.
final class FireworkRenderer {
    enum Failure: Error { case noDevice, missingTexture, pipeline, noBuffer }
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let moon: MTLTexture
    private let mythic:MythicRenderer
    private let disk: MTLRenderPipelineState
    private let aurora: MTLRenderPipelineState
    private let orbit: MTLRenderPipelineState
    private let stardust: MTLRenderPipelineState
    private let trails: MTLRenderPipelineState
    private let lights: MTLRenderPipelineState
    private let particles: MTLBuffer
    private let spans: [Range<Int>]
    let count: Int

    init(resources: URL) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { throw Failure.noDevice }
        self.device = gpu
        self.queue = queue
        let code = try String(contentsOf:resources.appendingPathComponent("Fireworks.metal"),encoding:.utf8)
        let celestial = try String(contentsOf:resources.appendingPathComponent("Celestial.metal"),encoding:.utf8)
        let garden = try String(contentsOf:resources.appendingPathComponent("Garden.metal"),encoding:.utf8)
        let ascension = try String(contentsOf:resources.appendingPathComponent("Ascension.metal"),encoding:.utf8)
        let nature = try String(contentsOf:resources.appendingPathComponent("Nature.metal"),encoding:.utf8)
        let library = try gpu.makeLibrary(source:[code,celestial,garden,ascension,nature].joined(separator:"\n"),options:nil)
        mythic = try MythicRenderer(gpu,library:library)
        func pipeline(_ name: String) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = library.makeFunction(name:name+"Vertex")
            p.fragmentFunction = library.makeFunction(name:name+"Fragment")
            guard p.vertexFunction != nil, p.fragmentFunction != nil, let blend = p.colorAttachments[0] else {
                throw Failure.pipeline
            }
            blend.pixelFormat = .bgra8Unorm
            blend.isBlendingEnabled = true
            blend.sourceRGBBlendFactor = .one
            blend.destinationRGBBlendFactor = .oneMinusSourceColor
            blend.sourceAlphaBlendFactor = .one
            blend.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try gpu.makeRenderPipelineState(descriptor:p)
        }
        self.disk = try pipeline("moon")
        self.aurora = try pipeline("aurora")
        self.orbit = try pipeline("orbit")
        self.stardust = try pipeline("dust")
        self.trails = try pipeline("trail")
        self.lights = try pipeline("head")

        guard let image = MoonRenderer.makeTexture(from:resources.appendingPathComponent("moon-lroc-color.jpg")),
              let bytes = image.dataProvider?.data, let address = CFDataGetBytePtr(bytes) else { throw Failure.missingTexture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:image.width,
                                                                    height:image.height,mipmapped:false)
        descriptor.usage = .shaderRead
        guard let moon = gpu.makeTexture(descriptor:descriptor) else { throw Failure.missingTexture }
        withExtendedLifetime(bytes) {
            moon.replace(region:MTLRegionMake2D(0,0,image.width,image.height),mipmapLevel:0,
                         withBytes:address,bytesPerRow:image.bytesPerRow)
        }
        self.moon = moon
        let sparks = FireworkScene().sparks.sorted { $0.center.z < $1.center.z }
        count = sparks.count
        guard MemoryLayout<Spark>.stride == 80, let buffer = sparks.withUnsafeBytes({ bytes -> MTLBuffer? in
            guard let base = bytes.baseAddress else { return nil }
            return gpu.makeBuffer(bytes:base,length:bytes.count,options:.storageModeShared)
        }) else { throw Failure.noBuffer }
        particles = buffer
        // Each bucket includes every spark visible at any point in that 1/8 s.
        var ranges = [Range<Int>]()
        for i in 0..<Int(8*FireworkScene.duration) {
            let begin = Float(i)/8, end = Float(i+1)/8
            let first = sparks.firstIndex { $0.center.z+$0.center.w > begin } ?? count
            let last = sparks.firstIndex { $0.center.z >= end } ?? count
            ranges.append(min(first,last)..<last)
        }
        spans = ranges
    }

    /// The preview path and the live CAMetalLayer use exactly the same render pass.
    @discardableResult
    func render(to output: MTLTexture, at seconds: Double, effect:CompletionEffect = .fireworks, present drawable: CAMetalDrawable? = nil) -> MTLCommandBuffer? {
        guard effect != .random, seconds.isFinite, output.pixelFormat == .bgra8Unorm,
              let command = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
        let spatial = effect.usesDepth
        if spatial && !mythic.attach(to:pass,target:output) { return nil }
        let unit = 800 / Float(min(output.width,output.height))
        var frame = SIMD4(Float(output.width)*unit,Float(output.height)*unit,Float(seconds),unit)
        if CompletionEffect.nature.contains(effect),
           !mythic.prepareTerrain(command,effect:effect,frame:frame,width:output.width) {return nil}
        guard let encoder = command.makeRenderCommandEncoder(descriptor:pass) else { return nil }
        encoder.setVertexBytes(&frame,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        if seconds >= 0 && seconds < FireworkScene.duration && effect == .fireworks {
            encoder.setRenderPipelineState(disk)
            encoder.setFragmentTexture(moon,index:0)
            encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
            let range = spans[Int(seconds*8)]
            if !range.isEmpty {
                encoder.setVertexBuffer(particles,offset:range.lowerBound*MemoryLayout<Spark>.stride,index:1)
                encoder.setRenderPipelineState(trails)
                encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:24,instanceCount:range.count)
                encoder.setRenderPipelineState(lights)
                encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:range.count)
            }
        } else if spatial {
            if seconds > 0 && seconds < FireworkScene.duration {
                encoder.setFragmentTexture(moon,index:0)
                mythic.draw(encoder,effect:effect)
            }
        } else if seconds > 0 && seconds < FireworkScene.duration {
            var mode:UInt32 = effect == .aurora ? 0 : 1
            encoder.setVertexBytes(&mode,length:4,index:2)
            encoder.setRenderPipelineState(effect == .aurora ? aurora : orbit)
            if effect == .aurora {
                encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:1026,instanceCount:3)
            } else {
                encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4)
            }
            encoder.setRenderPipelineState(stardust)
            encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:effect == .aurora ? 930 : 3900)
        }
        encoder.endEncoding()
        if let drawable { command.present(drawable) }
        command.commit()
        return command
    }
}
