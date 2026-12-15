import Foundation
import Metal

/// Geometry in these scenes must self-occlude, unlike screen-blended sparks.
/// Transient depth is allocated only for an active 3D scene, never for the notch.
final class MythicRenderer {
    private let gpu:MTLDevice
    private struct Attachments {
        let depth:MTLTexture
        let color:MTLTexture?
    }
    private var targets = [SIMD2<Int32>:Attachments]()
    private let samples:Int
    private let solid, test, flat:MTLDepthStencilState
    private let petal, stamen, veil, branch, motes:MTLRenderPipelineState
    private let sky, silhouettes, lightning, relic, ribbons, burst:MTLRenderPipelineState
    private let panorama, vignette, rain, ripple:MTLRenderPipelineState
    private let terrain:MTLComputePipelineState
    private var columns:MTLBuffer?
    private let indices, jewel:MTLBuffer
    private let indexCount, jewelCount:Int

    init(_ device:MTLDevice, library:MTLLibrary) throws {
        gpu = device
        guard let heights = library.makeFunction(name:"terrainColumns") else { throw FireworkRenderer.Failure.pipeline }
        terrain = try device.makeComputePipelineState(function:heights)
        let coverage = device.supportsFamily(.apple3) && device.supportsTextureSampleCount(4) ? 4:1
        samples = coverage
        func depth(_ compare:MTLCompareFunction,_ write:Bool) throws -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = write
            guard let state = device.makeDepthStencilState(descriptor:d) else { throw FireworkRenderer.Failure.pipeline }
            return state
        }
        solid = try depth(.lessEqual,true)
        test = try depth(.lessEqual,false)
        flat = try depth(.always,false)
        func pipeline(_ base:String, clear:Bool = false) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.label = base
            p.vertexFunction = library.makeFunction(name:base+"Vertex")
            p.fragmentFunction = library.makeFunction(name:base+"Fragment")
            p.depthAttachmentPixelFormat = .depth32Float
            p.rasterSampleCount = coverage
            guard p.vertexFunction != nil, p.fragmentFunction != nil, let a = p.colorAttachments[0]
            else { throw FireworkRenderer.Failure.pipeline }
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = clear ? .oneMinusSourceAlpha : .oneMinusSourceColor
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor:p)
        }
        petal = try pipeline("petal",clear:true)
        stamen = try pipeline("stamen",clear:true)
        veil = try pipeline("veil",clear:true)
        branch = try pipeline("branch",clear:true)
        motes = try pipeline("motes")
        sky = try pipeline("sky",clear:true)
        silhouettes = try pipeline("procession",clear:true)
        lightning = try pipeline("lightning")
        relic = try pipeline("relic",clear:true)
        ribbons = try pipeline("ribbons")
        burst = try pipeline("burst")
        panorama = try pipeline("panorama",clear:true)
        vignette = try pipeline("vignette",clear:true)
        rain = try pipeline("rain",clear:true)
        ripple = try pipeline("ripple")
        // Curved, indexed 12 x 32 patches. Metal shares the topology across
        // all petals. Every instance has its own opening, hinge, curl and fall.
        var mesh = [UInt16]()
        for row in 0..<32 {
            for column in 0..<12 {
                let a = UInt16(row*13+column), b = a+13
                mesh.append(contentsOf:[a,a+1,b,b,a+1,b+1])
            }
        }
        func buffer<T>(_ values:[T]) throws -> MTLBuffer {
            guard let b = values.withUnsafeBytes({ data in
                data.baseAddress.flatMap { device.makeBuffer(bytes:$0,length:data.count,options:.storageModeShared) }
            }) else { throw FireworkRenderer.Failure.noBuffer }
            return b
        }
        indexCount = mesh.count
        indices = try buffer(mesh)
        let geometry = DivineSword().vertices
        jewelCount = geometry.count
        jewel = try buffer(geometry)
    }

    func attach(to pass:MTLRenderPassDescriptor, target:MTLTexture) -> Bool {
        let key = SIMD2(Int32(target.width),Int32(target.height))
        if targets[key] == nil {
            func transient(_ format:MTLPixelFormat)->MTLTexture? {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,
                                width:target.width,height:target.height,mipmapped:false)
                desc.usage = .renderTarget
                desc.storageMode = gpu.supportsFamily(.apple3) ? .memoryless : .private
                if samples>1 { desc.textureType = .type2DMultisample; desc.sampleCount = samples }
                return gpu.makeTexture(descriptor:desc)
            }
            guard let depth = transient(.depth32Float) else { return false }
            let aa = samples>1 ? transient(.bgra8Unorm):nil
            guard samples==1 || aa != nil else {return false}
            if targets.count >= 4 { targets.removeAll(keepingCapacity:true) }
            targets[key] = Attachments(depth:depth,color:aa)
        }
        guard let buffers = targets[key] else {return false}
        if let aa = buffers.color {
            pass.colorAttachments[0].texture = aa
            pass.colorAttachments[0].resolveTexture = target
            pass.colorAttachments[0].storeAction = .multisampleResolve
        }
        pass.depthAttachment.texture = buffers.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        return true
    }
    // A single in-order command queue consumes this table before the next
    // display writes it. Keep only the largest allocation, one entry per column.
    func prepareTerrain(_ command:MTLCommandBuffer, effect:CompletionEffect, frame:SIMD4<Float>, width:Int) -> Bool {
        let bytes = width*5*MemoryLayout<Float>.stride
        if columns == nil || columns!.length < bytes {
            columns = gpu.makeBuffer(length:bytes,options:.storageModePrivate)
        }
        guard let columns else {return false}
        guard effect == .landscape else {return true}
        guard let compute = command.makeComputeCommandEncoder() else {return false}
        var values = frame
        compute.setComputePipelineState(terrain)
        compute.setBytes(&values,length:MemoryLayout<SIMD4<Float>>.stride,index:0)
        compute.setBuffer(columns,offset:0,index:1)
        compute.dispatchThreads(MTLSize(width:width,height:1,depth:1),
            threadsPerThreadgroup:MTLSize(width:terrain.threadExecutionWidth,height:1,depth:1))
        compute.endEncoding()
        return true
    }
    func draw(_ encoder:MTLRenderCommandEncoder, effect:CompletionEffect) {
        func strips(_ pipeline:MTLRenderPipelineState,_ vertices:Int,_ copies:Int) {
            encoder.setRenderPipelineState(pipeline)
            encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:vertices,instanceCount:copies)
        }
        encoder.setDepthStencilState(flat)
        let mode: UInt32
        switch effect {
        case .blossom: mode = 0
        case .lycoris: mode = 1
        case .sakura: mode = 2
        case .sword: mode = 3
        case .convergence: mode = 4
        case .thunder: mode = 5
        case .landscape: mode = 6
        case .rainbow: mode = 7
        default: return
        }
        var style = mode
        encoder.setVertexBytes(&style,length:MemoryLayout<UInt32>.stride,index:2)
        if CompletionEffect.flowers.contains(effect) {
            let counts = [(1,56,132,185), (21,3*6*6,3*6*7,980), (25,72*5+96,72*9,70)][Int(mode)]
            strips(veil,4,1)
            encoder.setDepthStencilState(solid)
            strips(branch,194,counts.0)
            encoder.setRenderPipelineState(petal)
            encoder.drawIndexedPrimitives(type:.triangle,indexCount:indexCount,indexType:.uint16,
                indexBuffer:indices,indexBufferOffset:0,instanceCount:counts.1)
            strips(stamen,82,counts.2)
            encoder.setDepthStencilState(test)
            strips(motes,4,counts.3)
        } else if CompletionEffect.nature.contains(effect) {
            encoder.setFragmentBuffer(columns,offset:0,index:1)
            strips(panorama,4,1)
            if effect == .landscape {
                strips(vignette,4,179)
            } else {
                strips(ripple,4,174)
                strips(rain,4,1900)
            }
        } else {
            strips(sky,4,1)
            if effect == .convergence { strips(silhouettes,32,137) }
            if effect == .thunder { strips(lightning,386,174) }
            encoder.setDepthStencilState(solid)
            encoder.setRenderPipelineState(relic)
            encoder.setVertexBuffer(jewel,offset:0,index:1)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:jewelCount)
            encoder.setDepthStencilState(test)
            strips(ribbons,258,58)
            strips(burst,4,1350)
        }
        encoder.setDepthStencilState(nil)
    }
}
