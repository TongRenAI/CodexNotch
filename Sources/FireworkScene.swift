import Foundation
import simd

// 800 units = the display's short side. Particle motion is evaluated in the
// shader at the common wall-clock time, never integrated once per screen/frame.
struct Spark {
    var center: SIMD4<Float>  // normalized x, y, birth time, lifetime
    var origin: SIMD4<Float>  // x, y, z, drag
    var speed: SIMD4<Float>   // vx, vy, vz, gravity
    var tint: SIMD4<Float>    // color, radius
    var style: SIMD4<Float>   // trail length, random phase, style, gain
}

struct FireworkScene {
    static let duration: Double = 8
    typealias V = SIMD3<Float>
    private enum Style: Int { case star, ember, flash, comet, heart, willow, flower, cometDust }
    private enum Shape { case peony, ring, willow }
    private static let gold = V(1.00,0.64,0.22)
    private static let cream = V(1.00,0.89,0.62)
    private static let coral = V(1.00,0.32,0.35)
    private static let rose = V(1.00,0.17,0.49)
    private static let lilac = V(0.69,0.48,1.00)
    private static let ice = V(0.50,0.84,1.00)
    private static let azure = V(0.13,0.51,1.00)
    private static let jade = V(0.19,1.00,0.80)
    private var seed: UInt64
    private var center = SIMD2<Float>(repeating:0)
    private(set) var sparks: [Spark] = []

    init(seed: UInt64 = 0xDEC14) {
        self.seed = seed
        sparks.reserveCapacity(18000)
        // Three movements, with staggered secondary blooms and space for the moon.
        bloom(0.91,0.265,0.61,188,.peony,Self.azure,Self.ice,hearts:3)
        bloom(1.54,0.675,0.475,183,.ring,Self.rose,Self.lilac)
        bloom(2.31,0.478,0.675,207,.willow,Self.gold,Self.cream)
        bloom(3.06,0.184,0.435,148,.ring,Self.coral,Self.gold)
        bloom(3.63,0.774,0.485,168,.peony,Self.jade,Self.ice,hearts:4)
        bloom(4.38,0.457,0.542,192,.peony,Self.lilac,Self.rose)
        bloom(5.26,0.221,0.544,183,.ring,Self.azure,Self.ice)
        bloom(5.62,0.746,0.469,183,.peony,Self.rose,Self.coral,hearts:5)
        bloom(6.03,0.486,0.660,229,.willow,Self.gold,Self.cream)
    }

    private mutating func rand(_ low: Float = 0, _ high: Float = 1) -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return low + (high-low) * Float(seed >> 40) / 16777216
    }

    private mutating func add(_ born: Float, _ life: Float, _ at: V, _ velocity: V,
                              _ drag: Float, _ gravity: Float, _ color: V, _ width: Float,
                              _ trail: Float, _ kind: Style, _ gain: Float = 1) {
        let phase = rand(0,6.28318)
        sparks.append(Spark(center:SIMD4(center.x,center.y,born,life),origin:SIMD4(at,drag),
                            speed:SIMD4(velocity,gravity),tint:SIMD4(color,width),
                            style:SIMD4(trail,phase,Float(kind.rawValue),gain)))
    }

    private mutating func rise(_ time: Float, _ x: Float, _ y: Float, _ color: V) {
        let length = rand(0.76,0.91)
        let dx = (0.50-x)*145 + rand(-26,26)
        let start = time-length
        // Comets trace a curved arc. Specks branch off from the same path at
        // their own timestamps and carry a little upward speed before they fall.
        let headColor = Self.cream*0.78 + color*0.22
        add(start,length,V(dx,0,0),.zero,1,0,headColor,1.9,0.27,.comet,1.08)
        for _ in 0..<165 {
            let p = rand(0.03,0.985)
            let u = 1-p
            // Relative to each display’s height, including tall displays.
            let origin = V(dx*u+sin(p*Float.pi)*dx*0.19,-y*u*(0.33+0.67*u),0)
            let velocity = V(rand(-15,15),rand(12,68)*u,rand(-10,10))
            add(start+length*p,rand(0.16,0.53),origin,velocity,1.5,105,
                rand() < 0.35 ? headColor : Self.gold,rand(0.36,1.1),rand(0.02,0.085),.cometDust,rand(0.34,0.96))
        }
    }

    private mutating func bloom(_ t: Float,_ x: Float,_ y: Float,_ radius: Float,_ shape: Shape,
                                _ a: V,_ b: V,hearts: Int = 0) {
        center = SIMD2(x,y)
        rise(t,x,y,a)
        let willow = shape == .willow, ring = shape == .ring
        let count = willow ? 156 : (ring ? 128 : 150)
        let angle = rand(-0.58,0.58)
        add(t-0.025,0.34,.zero,.zero,1,0,Self.cream*0.68+a*0.32,30,0,.flash,0.9)
        for i in 0..<count {
            let idx = Float(i), ratio = (idx+0.5)/Float(count)
            var dir: V
            if ring {
                let theta = 2*Float.pi*ratio+rand(-0.009,0.009)
                let u = cos(theta), v = sin(theta)*0.74
                dir = V(u*cos(angle)-v*sin(angle),u*sin(angle)+v*cos(angle),sin(theta)*0.672)
            } else {
                let z = 1-2*ratio, r = sqrt(max(0,1-z*z))
                let phi = idx*2.399963+angle+rand(-0.045,0.045)
                dir = V(r*cos(phi),r*sin(phi),z)
            }
            let drag: Float = willow ? rand(1.13,1.49) : rand(1.51,1.9)
            let gravity: Float = willow ? rand(124,171) : rand(68,98)
            let speed = radius*drag/(1-exp(-drag*1.06))
            var velocity = dir*speed*(ring ? rand(0.98,1.025) : rand(0.82,1.055))
            if willow { velocity.y = velocity.y*0.89+42 }
            let palette = i % 7 == 0 ? Self.cream : (i % 3 == 0 ? b : a)
            let color = palette * rand(0.90,1.0)
            let life = willow ? rand(1.61,2.46) : (ring ? rand(1.66,2.02) : rand(1.28,1.91))
            let width = ring ? rand(1.10,1.74) : rand(0.89,1.74)
            let trail = willow ? rand(0.62,1.14) : rand(0.27,0.59)
            let birth = t+rand(0,0.047)
            add(birth,life,.zero,velocity,drag,gravity,color,width,trail,willow ? .willow : .star,rand(0.77,1.04))
            // The incandescent fragments inherit momentum at the exact point
            // where they separate. They cool and fall faster than their parent.
            let fragments = willow ? 16 : (ring ? 5 : 7)
            for _ in 0..<fragments {
                let s = life*rand(0.085,0.87)
                let q = exp(-s*drag), travel = (1-q)/drag
                var at = velocity*travel
                at.y -= gravity*(s-travel)/drag
                var child = velocity*q*rand(0.18,0.53)
                child += V(rand(-12,12),rand(-8,12)-gravity*travel*0.50,rand(-9,9))
                let shimmer = rand() < (willow ? 0.46 : 0.25)
                let c = shimmer ? Self.cream : color
                let glow = shimmer ? rand(0.6,1.10) : rand(0.26,0.68)
                add(birth+s,rand(0.22,willow ? 0.74 : 0.50),at,child,1.86,105,c,
                    rand(0.47,shimmer ? 1.32 : 0.98),rand(0.025,0.093),.ember,glow)
            }
        }
        // A smaller, distinct inner ball opens one beat later.
        let core = willow ? Self.ice : (ring ? b : Self.cream)
        let n = ring ? 73 : 58
        for i in 0..<n {
            let angle = 2.399963*Float(i)
            let z = 1-2*(Float(i)+0.5)/Float(n)
            let r = sqrt(max(0,1-z*z)), speed = radius*rand(0.55,0.95)
            let velocity = V(cos(angle)*r,sin(angle)*r,z)*speed
            add(t+rand(0.07,0.17),rand(0.81,1.35),.zero,velocity,1.66,62,
                i%4 == 0 ? Self.cream : core,rand(0.78,1.48),rand(0.17,0.35),.star,0.95)
        }
        for i in 0..<(hearts > 0 ? hearts : 4) {
            let theta = (Float(i)+0.22)*2*Float.pi/Float(max(hearts,4)) + 0.23
            let spread = radius*rand(0.51,0.73)
            let p = V(cos(theta)*spread,sin(theta)*spread*0.84-7,0)
            let when = t+0.67+Float(i)*0.085+rand(0,0.12)
            if hearts > 0 { heart(when,p,rand(14,22)) }
            else { flower(when,p,willow ? Self.cream : b) }
        }
    }

    private mutating func heart(_ time: Float,_ at: V,_ size: Float) {
        let tilt = rand(-0.31,0.31)
        let color = rand() < 0.55 ? Self.rose : V(1.0,0.56,0.68)
        for i in 0..<37 {
            let a = Float(i)*Float.pi*2/37
            let x = sin(a)*sin(a)*sin(a)
            let y = (13*cos(a)-5*cos(2*a)-2*cos(3*a)-cos(4*a))/16
            let v = V(x*cos(tilt)-y*sin(tilt),y*cos(tilt)+x*sin(tilt),0)*size*4.15
            add(time+rand(0,0.028),rand(0.68,0.96),at,v,3.8,82,color,
                rand(0.75,1.04),0.076,.heart,1.1)
        }
    }

    private mutating func flower(_ time: Float,_ at: V,_ color: V) {
        let rotate = rand(0,1)
        add(time,0.29,at,.zero,1,0,color,6.5,0,.flash,0.46)
        for i in 0..<22 {
            let a = Float(i)*2*Float.pi/22+rotate
            let speed = rand(48,85) * (1+0.28*cos(a*5))
            add(time+rand(0,0.026),rand(0.46,0.83),at,V(cos(a),sin(a),0)*speed,
                2.25,71,i%3 == 0 ? Self.cream : color,rand(0.69,1.18),0.21,.flower,0.96)
        }
    }
}
