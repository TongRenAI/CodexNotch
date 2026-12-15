import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space,components: [r/255,g/255,b/255,a])!
}
func make(_ size: Int, at destination: URL) {
    let ctx = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,
                        space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    func rounded(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->CGPath {
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    let base = rounded(97,97,830,830,190)
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-14),blur:22,color:col(8,19,32,0.28))
    ctx.addPath(base); ctx.setFillColor(col(14,19,28)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(base); ctx.clip()
    let gradient = CGGradient(colorsSpace: space,colors:[col(44,63,84),col(15,22,35),col(5,9,18)] as CFArray,locations: [0,0.54,1])!
    ctx.drawLinearGradient(gradient,start:CGPoint(x:360,y:940),end:CGPoint(x:645,y:90),options:[])
    ctx.restoreGState()
    ctx.addPath(base); ctx.setLineWidth(6); ctx.setStrokeColor(col(233,251,255,0.18)); ctx.strokePath()
    ctx.setLineCap(.round)
    let point = CGPoint(x:376,y:496)
    func arc(_ from:CGFloat,_ to:CGFloat, _ c:CGColor) {
        ctx.addArc(center:point,radius:127,startAngle:from,endAngle:to,clockwise:true)
        ctx.setLineWidth(53); ctx.setStrokeColor(c); ctx.strokePath()
    }
    arc(CGFloat.pi/2,-CGFloat.pi*1.5,col(71,83,95))
    arc(CGFloat.pi/2,-CGFloat.pi*1.04,col(101,227,190))
    ctx.setFillColor(col(131,190,255))
    for (i,h) in [125,290,205,98].enumerated() {
        let len = CGFloat(h)
        ctx.addPath(rounded(576+CGFloat(i)*64,496-len/2,43,len,21.5)); ctx.fillPath()
    }
    ctx.addPath(rounded(363,808,298,56,28)); ctx.setFillColor(col(4,7,14)); ctx.fillPath()
    let file = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1,nil)!
    CGImageDestinationAddImage(file,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(file))
}
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        make(n * scale, at:folder.appendingPathComponent("icon_\(n)x\(n)"+(scale == 2 ? "@2x" : "")+".png"))
    }
}
