enum CompletionEffect: String, CaseIterable {
    case fireworks, aurora, orbit
    case blossom, lycoris, sakura
    case sword, convergence, thunder
    case landscape, rainbow
    case random
    static let scenes = allCases.filter { $0 != .random }
    static let flowers: Set<Self> = [.blossom, .lycoris, .sakura]
    static let swords: Set<Self> = [.sword, .convergence, .thunder]
    static let nature: Set<Self> = [.landscape, .rainbow]
    var usesDepth:Bool { Self.flowers.contains(self) || Self.swords.contains(self) || Self.nature.contains(self) }
    var name:String {
        switch self {
        case .fireworks: return tr("月夜烟花","Fireworks")
        case .aurora: return tr("极光星瀑","Aurora")
        case .orbit: return tr("引力星环","Orbit")
        case .blossom: return tr("月下昙花","Moonflower")
        case .lycoris: return tr("彼岸余烬","Ember Lily")
        case .sakura: return tr("水墨樱花","Ink Sakura")
        case .sword: return tr("一剑破云","Cloudbreaker")
        case .convergence: return tr("万剑归宗","Convergence")
        case .thunder: return tr("暗金雷霆","Thunderbolt")
        case .landscape: return tr("山水画卷","Ink Landscape")
        case .rainbow: return tr("雨霁彩虹","After the Rain")
        case .random: return tr("随机播放","Shuffle")
        }
    }
    var description:String {
        switch self {
        case .fireworks: return tr("月光下的烟花、爱心与金色流苏","Fireworks, hearts and golden trails in moonlight")
        case .aurora: return tr("青紫色极光舒展，流星从光幕间穿过","Meteors pass through curtains of teal and violet light")
        case .orbit: return tr("蓝金色光轨环绕暗星，星尘旋转飞散","Blue and gold rings spin around a dark star")
        case .blossom: return tr("银白昙花从水面绽开，落瓣触水泛起涟漪","A moonflower opens over water as petals fall into ripples")
        case .lycoris: return tr("红日下彼岸花旋开，花丝化作余烬升空","A red lily blooms at sunset and dissolves into sparks")
        case .sakura: return tr("樱花沿墨枝次第盛开，落英随长风起舞","Cherry blossoms drift from ink-brushed branches")
        case .sword: return tr("银黑长剑俯冲贴近云海，转身掠起，破云而出","A silver blade dives and rises through a sea of clouds")
        case .convergence: return tr("群剑绕阵旋转，向心归一，横贯长空","Orbiting blades converge and streak across the sky")
        case .thunder: return tr("雷霆落下，暗金剑蓄力，斜掠向右上方","A flash of lightning sends a golden blade skyward")
        case .landscape: return tr("笔墨层层晕开，山间云动，孤舟过江","Mist rolls over painted mountains as a boat crosses the river")
        case .rainbow: return tr("雨点落入湖面，雨停云开，阳光和彩虹映上水面","A shower passes and a rainbow appears over the lake")
        case .random: return tr("打乱当前列表，每轮各播一次","Play each visible effect once in random order")
        }
    }
    static func restored(_ raw:String?) -> Self { raw.flatMap(Self.init(rawValue:)) ?? .fireworks }
}

/// Only presentation preferences change. Undoing removal never needs a re-install.
struct EffectLibrary {
    private(set) var hidden:Set<CompletionEffect>
    init(hidden:[String] = []) {
        let saved = Set(hidden.compactMap(CompletionEffect.init(rawValue:))).subtracting([.random])
        self.hidden = saved.count < CompletionEffect.scenes.count ? saved : []
    }
    var visible:[CompletionEffect] { CompletionEffect.scenes.filter { !hidden.contains($0) } }
    var encoded:[String] { hidden.map(\.rawValue).sorted() }
    func available(_ selection:CompletionEffect) -> CompletionEffect {
        hidden.contains(selection) ? (visible.first ?? .fireworks) : selection
    }
    mutating func hide(_ scene:CompletionEffect) {
        if scene != .random && visible.count>1 {hidden.insert(scene)}
    }
    mutating func restore(_ scene:CompletionEffect) { hidden.remove(scene) }
}

/// Resolve the choice once for each accepted presentation. Both displays and
/// every frame then use the same concrete scene.
struct EffectDeck {
    private var remaining = [CompletionEffect]()
    private var previous:CompletionEffect?
    private var lastList = [CompletionEffect]()
    mutating func take(_ selection:CompletionEffect, from library:EffectLibrary = EffectLibrary()) -> CompletionEffect {
        let options = library.visible
        guard selection == .random else {
            remaining.removeAll(keepingCapacity:true)
            let next = library.available(selection)
            previous = next
            return next
        }
        if remaining.isEmpty || options != lastList {
            lastList = options
            remaining = options.shuffled()
            if remaining.count > 1, remaining.last == previous {
                let other = Int.random(in:0..<(remaining.count-1))
                remaining.swapAt(other,remaining.count-1)
            }
        }
        let next = remaining.removeLast()
        previous = next
        return next
    }
}
