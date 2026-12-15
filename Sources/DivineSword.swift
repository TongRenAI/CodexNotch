import Foundation
import simd

/// A stylised, right-facing flying spirit. The same sculpted silhouette takes
/// light from three different skies. Small changes in roll reveal the inlays.
struct DivineSword {
    typealias V = SIMD3<Float>
    typealias Color = SIMD4<Float>
    struct Vertex {
        let position:SIMD4<Float>
        let normal:SIMD4<Float>
        let tint:Color
    }
    private(set) var vertices = [Vertex]()
    private let oldGold = Color(0.82,0.57,0.29,0)
    private let champagne = Color(1,0.832,0.529,0)
    private let silver = Color(0.89,0.951,1,1)
    private let enamel = Color(0.42,0.89,1,2)
    private let ink = Color(0.099,0.159,0.193,3)
    private let silk = Color(0.063,0.106,0.134,4)
    private let light = Color(0.688,0.971,1,5)
    private let damask = Color(0.31,0.415,0.49,6)
    private let rim = Color(0.887,0.974,1,7)
    private let brass = Color(0.68,0.447,0.259,8)

    init() {
        vertices.reserveCapacity(54000)
        silhouette()
        flightFeathers()
        knot()
    }

    private mutating func face(_ a:V,_ b:V,_ c:V,_ color:Color) {
        let n = simd_cross(b-a,c-a)
        guard simd_length_squared(n)>0.000001 else {return}
        let normal = SIMD4<Float>(simd_normalize(n),0)
        vertices.append(Vertex(position:SIMD4(a,1),normal:normal,tint:color))
        vertices.append(Vertex(position:SIMD4(b,1),normal:normal,tint:color))
        vertices.append(Vertex(position:SIMD4(c,1),normal:normal,tint:color))
    }
    /// A faceted tube along a plane curve. The depth axis and the planar
    /// perpendicular form a stable frame even at tight bends in the scrollwork.
    private mutating func strand(_ path:[V],_ radii:[Float],_ color:Color, sides:Int=6, relief:Float=0.74) {
        var previous = [V]()
        for i in path.indices {
            let tangent = path[min(i+1,path.count-1)]-path[max(0,i-1)]
            let width = simd_normalize(V(tangent.y,-tangent.x,0))*radii[i]
            let z = V(0,0,relief*radii[i])
            let ring = (0..<sides).map { j -> V in
                let a = 2*Float.pi*Float(j)/Float(sides)
                return path[i]+cos(a)*width+sin(a)*z
            }
            if i>0 {
                for j in ring.indices {
                    let k=(j+1)%sides
                    face(previous[j],previous[k],ring[k],color)
                    face(previous[j],ring[k],ring[j],color)
                }
            }
            previous = ring
        }
    }
    private mutating func curve(_ p:V,_ q:V,_ r:V,_ s:V,_ widths:V,_ color:Color,segments:Int=18) {
        var path=[V](), radii=[Float]()
        for j in 0...segments {
            let f=Float(j)/Float(segments),g=1-f
            let a=p*(g*g*g)+q*(3*g*g*f)
            let b=r*(3*g*f*f)+s*(f*f*f)
            path.append(a+b)
            radii.append(g*g*widths.x + 2*g*f*widths.y + f*f*widths.z)
        }
        strand(path,radii,color)
    }

    // A faceted surface of revolution for the bronze accents, onyx and cord.
    private mutating func sweep(_ shape:[V],_ material:Color,sides:Int=14) {
        var previous = [V]()
        for row in shape {
            let loop = (0..<sides).map { i -> V in
                let a = .pi*2*Float(i)/Float(sides)
                return V(row.x,row.y*cos(a),row.z*sin(a))
            }
            if !previous.isEmpty {
                for j in loop.indices {
                    let k=(j+1)%sides
                    face(previous[j],previous[k],loop[k],material)
                    face(previous[j],loop[k],loop[j],material)
                }
            }
            previous = loop
        }
    }
    private mutating func silhouette() {
        // Layered long facets, fine lines of brushed silver and a dark central
        // field. The narrow polished planes catch a moving sliver of sky.
        let profile:[V] = [V(-7,22,8.3),V(31,22,8.2),V(93,19,7.8),V(397,14.4,5.8),
                           V(528,12.7,4.6),V(570,10,3.5),V(608,5.1,1.7),V(637,0.015,0.008)]
        let section:[SIMD2<Float>] = [
            SIMD2(0,1), SIMD2(0.044,0.98), SIMD2(0.113,0.878), SIMD2(0.239,0.74),
            SIMD2(0.295,0.82), SIMD2(0.633,0.53), SIMD2(0.703,0.476),
            SIMD2(0.913,0.18), SIMD2(1,0)]
        let colors=[light,silver,ink,damask,silver,ink,damask,rim]
        for side:Float in [-1,1] {
            for relief:Float in [-1,1] {
                for i in 0..<(profile.count-1) {
                    func point(_ m:Int, _ k:Int) -> V {
                        let s=profile[m], q=section[k]
                        return V(s.x,s.y*q.x*side,s.z*q.y*relief)
                    }
                    for j in colors.indices {
                        let a=point(i,j), b=point(i+1,j), c=point(i+1,j+1), d=point(i,j+1)
                        face(a,b,c,colors[j])
                        face(a,c,d,colors[j])
                    }
                }
            }
        }
        sweep([V(-48,13,12),V(-25,16,15),V(1,32,15),V(19,25,13),V(48,11,10),V(109,0,0)],ink)
        sweep([V(-41,14,13),V(-38,18,14),V(-35,18,14),V(-33,15,12)],champagne)
        sweep([V(-30,16,15),V(-26,20,15),V(-22,17,13)],oldGold)
    }

    private mutating func flightFeathers() {
        // Back-swept and forward-swept feather scrolls leave genuine openings
        // through the silhouette. Fine highlight lines follow their curvature.
        for y:Float in [-1,1] {
            func p(_ x:Float,_ h:Float,_ z:Float=0)->V { V(x,h*y,z) }
            curve(p(-18,11),p(19,21),p(-1,52),p(59,74),V(12,12,0.09),oldGold,segments:27)
            curve(p(-14,11,0.4),p(-16,27),p(0,48),p(40,57),V(9,7,0.22),ink)
            curve(p(-26,8),p(-31,31),p(-37,43),p(-8,65),V(6,6,0.12),oldGold)
            curve(p(-15,11),p(-36,27),p(-5,29),p(1,44),V(6,2,2),champagne)
            curve(p(-15,12),p(27,47),p(38,38),p(74,37),V(9,8,0.05),ink)
            curve(p(5,24),p(18,41),p(57,33),p(81,46),V(4,4.1,0.1),oldGold)
            for z:Float in [-1,1] {
                func q(_ x:Float,_ h:Float,_ d:Float)->V { p(x,h,d*z) }
                curve(q(-34,6,11),q(3,43,14),q(17,7,12),q(98,1,7),V(3,6.1,0.21),oldGold,segments:23)
                curve(q(-20,8,13),q(6,31,16),q(36,7,11),q(81,1.3,8),V(1,2.4,0.14),champagne)
                curve(q(-23,9,12),q(-1,17,16),q(11,15,16),q(34,2,12),V(1.6,1.7,0.24),enamel)
                curve(q(-9,19,8),q(17,23,8),q(1,54,5),q(59,74,0),V(2.3,1.8,0.1),champagne)
                curve(q(-11,18,7),q(-2,31,8),q(4,50,4),q(28,57,1),V(1.9,1.4,0.1),damask)
                curve(q(-25,10,4),q(-31,33,5),q(-32,44,4),q(-8,65,0),V(1.7,1.3,0.1),champagne)
                curve(q(-1,18,7),q(23,41,7),q(46,34,5),q(76,38,0),V(2,1.54,0.15),silver)
                curve(q(-5,0,15),q(14,4,16),q(28,1.4,14),q(66,0,11),V(2.1,1.34,0.07),oldGold)
                curve(q(34,7,11),q(43,4,12),q(56,3,11),q(116,0,8),V(1.34,1,0.07),champagne)
                curve(q(-20,0,16),q(-2,14,20),q(4,8,19),q(25,0,15),V(1,1.8,0.13),champagne)
                curve(q(-17,0,18),q(-8,5,21),q(7,5,19),q(20,0,17),V(1.2,2.74,0.1),enamel)
            }
        }
        sweep([V(-21,0,17),V(-10,7,18.3),V(4,8,19.4),V(22,0,16.6)],ink,sides:8)
    }
    private mutating func knot() {
        sweep([V(-198,7,7),V(-176,12,12),V(-145,11,10),V(-101,9,9),V(-42,12,12),V(-30,13,13)],silk)
        // Counter-rotating cord highlights give a weave visible during banking.
        for sign:Float in [-1,1] {
            for n in 0..<2 {
                for j in 0..<138 {
                    func threadPoint(_ i:Int,_ delta:Float)->V {
                        let f=Float(i)/138
                        let angle = (Float(n)+11*f*sign)*Float.pi
                        let rad:Float=10.2+2.42*pow(2*f-1,2)+sign*0.18
                        return V(-178+134*f+delta,cos(angle)*rad,sin(angle)*rad)
                    }
                    let a=threadPoint(j,-1.2),b=threadPoint(j,1.2)
                    let c=threadPoint(j+1,1.2),d=threadPoint(j+1,-1.2)
                    face(a,b,c,damask)
                    face(a,c,d,damask)
                }
            }
        }
        for x:Float in [-180,-173,-58,-52,-46] {
            sweep([V(x-2,11,11),V(x-1,13,13),V(x+1,13,13),V(x+2,11,11)],oldGold)
        }
        sweep([V(-234,0,0),V(-219,14,12),V(-202,18,15),V(-184,10,9),V(-176,11,9)],ink)
        sweep([V(-204,17,15),V(-201,20,17),V(-198,17,15),V(-191,13,12)],champagne)
        sweep([V(-198,16,15),V(-192,15,14),V(-190,12,10)],brass)
        for y:Float in [-1,1] {
            curve(V(-233,0,0),V(-207,8*y,0),V(-211,28*y,0),V(-171,19*y,0),V(1.52,5.2,0.07),oldGold)
            for z:Float in [-1,1] {
                curve(V(-231,0,0),V(-214,11*y,11*z),V(-204,3*y,17*z),V(-190,0,14*z),V(0.3,2.47,0.14),champagne)
                curve(V(-221,0,12*z),V(-202,3*y,18*z),V(-192,1*y,16*z),V(-186,0,13*z),V(0.14,1.7,0.08),enamel)
            }
        }
    }
}
