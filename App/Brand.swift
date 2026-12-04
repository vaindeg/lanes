import SwiftUI
import AppKit

// MARK: - The mark
//
// Variant D picked by the owner: three hollow rings joined by gently bowed chains of dots (bigger at the rings,
// smaller towards the middle). Left node largest and brightest, top right medium, bottom smallest and dimmest;
// a soft glow, strongest round the big node. Small sizes pull the nodes closer together so they still read.
// Tools/make-icon.swift draws the app icon from the same numbers: change both together.

enum LanesBrand {
    struct Node {
        /// Centre and radius on the icon's 1024 canvas (y grows downward).
        var center: CGPoint
        var radius: CGFloat
        /// 0…1: opacity of the ring (links take the mean of their ends).
        var brightness: Double
        /// Glow strength, 0…1.
        var glow: Double
    }

    static let left = Node(center: CGPoint(x: 318, y: 478), radius: 100, brightness: 1.00, glow: 0.7)
    static let right = Node(center: CGPoint(x: 726, y: 322), radius: 76, brightness: 0.78, glow: 0.5)
    static let bottom = Node(center: CGPoint(x: 596, y: 752), radius: 60, brightness: 0.55, glow: 0.35)
    static let nodes = [left, right, bottom]
    /// Links as pairs of node indexes.
    static let links = [(0, 1), (0, 2), (1, 2)]
    /// Ring stroke as a share of the radius.
    static let strokeK: CGFloat = 0.30
    /// How far a link bows outward, as a share of its length.
    static let bowK: CGFloat = 0.04
    /// Space between a ring's outer edge and the first dot; spacing between dots (icon units).
    static let ringGap: CGFloat = 34
    static let dotStep: CGFloat = 46
    /// Square around the composition (rings included) on the 1024 canvas: what `LanesMark` fits into its frame.
    static let box = CGRect(x: 198, y: 218, width: 620, height: 620)
    /// Small sizes: nodes pulled 14 % towards the centre, rings 6 % smaller (proportional, a touch less so they
    /// still read), slightly thicker rings, fitted into a tighter box.
    static let compactPull: CGFloat = 0.86
    static let compactGrow: CGFloat = 0.94
    static let compactStrokeK: CGFloat = 0.34
    static let compactBox = CGRect(x: 237, y: 250, width: 550, height: 550)
    /// Below this side (points) the compact layout is used.
    static let compactBelow: CGFloat = 40
    static let accent = Color(hex: 0x3EE6B4)

    static let restLengths: [CGFloat] = links.map { a, b in
        hypot(nodes[b].center.x - nodes[a].center.x, nodes[b].center.y - nodes[a].center.y)
    }
    static var centroid: CGPoint {
        CGPoint(x: nodes.map(\.center.x).reduce(0, +) / 3, y: nodes.map(\.center.y).reduce(0, +) / 3)
    }

    /// What one frame of the mark looks like: node centres in icon units plus per-node and per-link extras.
    struct Pose {
        var centers: [CGPoint] = LanesBrand.nodes.map(\.center)
        /// Multiplies each node's radius (intro grows them from 0).
        var scale: [CGFloat] = [1, 1, 1]
        /// Extra brightness per node (a pulse), added to the base and clamped.
        var lift: [Double] = [0, 0, 0]
        /// Sideways bend per link in icon units, signed (positive = outward). Straight at rest.
        var bend: [CGFloat] = [0, 0, 0]
        /// How much of each link is drawn, 0…1, from both ends towards the middle (intro).
        var reach: CGFloat = 1
        /// Opacity of all links.
        var linkOpacity: Double = 1
        /// How much of each ring is drawn, 0…1, clockwise from the top (intro).
        var trim: [CGFloat] = [1, 1, 1]
        /// Grows to send a wave of light along the dot chains (icon units travelled); 0 = no wave.
        var dashPhase: CGFloat = 0
    }

    /// Draws the mark into `rect` (a square). `compact` (default: below `compactBelow`) uses the closer small-size layout.
    static func draw(_ ctx: GraphicsContext, in rect: CGRect, pose: Pose = Pose(), glow: Bool = true, compact: Bool? = nil) {
        let side = min(rect.width, rect.height)
        let small = compact ?? (side < compactBelow)
        let frame = small ? compactBox : box
        let k = side / frame.width
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: origin.x + (p.x - frame.minX) * k, y: origin.y + (p.y - frame.minY) * k) }
        let c0 = centroid
        let pull: CGFloat = small ? compactPull : 1
        let centers: [CGPoint] = pose.centers.map { p in CGPoint(x: c0.x + (p.x - c0.x) * pull, y: c0.y + (p.y - c0.y) * pull) }
        let grow: CGFloat = small ? compactGrow : 1
        let sk: CGFloat = small ? compactStrokeK : strokeK
        let center = CGPoint(x: centers.map(\.x).reduce(0, +) / 3, y: centers.map(\.y).reduce(0, +) / 3)
        func bright(_ i: Int) -> Double { min(1, max(0, nodes[i].brightness + pose.lift[i])) }
        func radius(_ i: Int) -> CGFloat { nodes[i].radius * grow * pose.scale[i] }

        func drawLinks(_ c: GraphicsContext, glowPass: Bool) {
            for (li, (a, b)) in links.enumerated() {
                let pa = centers[a], pb = centers[b]
                let dx = pb.x - pa.x, dy = pb.y - pa.y
                let len = max(hypot(dx, dy), 0.001)
                let mid = CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2)
                var nx = -dy / len, ny = dx / len
                if (mid.x - center.x) * nx + (mid.y - center.y) * ny < 0 { nx = -nx; ny = -ny }
                let bow = len * bowK + pose.bend[li]
                let ctrl = CGPoint(x: mid.x + nx * bow * 2, y: mid.y + ny * bow * 2)
                func at(_ t: CGFloat) -> CGPoint {
                    let u = 1 - t
                    return CGPoint(x: u * u * pa.x + 2 * u * t * ctrl.x + t * t * pb.x, y: u * u * pa.y + 2 * u * t * ctrl.y + t * t * pb.y)
                }
                let t0 = (radius(a) * (1 + sk / 2) + ringGap) / len
                let t1 = 1 - (radius(b) * (1 + sk / 2) + ringGap) / len
                guard t1 - t0 > 0.03 else { continue }
                // Dot count from the resting layout, so a stretched link spreads its dots instead of adding more.
                let rest = restLengths[li] * pull
                let span = rest - (nodes[a].radius + nodes[b].radius) * grow * (1 + sk / 2) - 2 * ringGap
                let step = small ? dotStep * 1.2 : dotStep
                let n = max(3, Int((span / step).rounded()) + 1)
                let stretch = min(1.15, max(0.6, pow(rest / len, 0.7)))
                for i in 0..<n {
                    let f = CGFloat(i) / CGFloat(n - 1)
                    // Intro: dots appear from both rings towards the middle.
                    guard min(f, 1 - f) * 2 <= pose.reach + 0.001 else { continue }
                    let p = pt(at(t0 + (t1 - t0) * f))
                    let base = (nodes[a].radius + (nodes[b].radius - nodes[a].radius) * f) * grow * (small ? 0.22 : 0.19)
                    // A wave of light running along the chain (intro styles).
                    let wave: Double = pose.dashPhase > 0
                        ? pow(max(0, cos(2 * .pi * (Double(f * len) - Double(pose.dashPhase)) / 320)), 8) : 0
                    let r = max(small ? 0.6 : 0.5, base * (1 - 0.38 * sin(.pi * f)) * stretch * k)
                        * CGFloat(1 + 0.3 * wave) * (glowPass ? 1.5 : 1)
                    let alpha = min(1, (bright(a) + (bright(b) - bright(a)) * Double(f)) * pose.linkOpacity + 0.3 * wave)
                    guard alpha > 0.01 else { continue }
                    c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                           with: .color(accent.opacity(glowPass ? alpha * 0.4 : alpha)))
                }
            }
        }

        func drawNodes(_ c: GraphicsContext, glowPass: Bool) {
            for (i, node) in nodes.enumerated() {
                guard pose.scale[i] > 0.01 else { continue }
                let trim = min(1, max(0, pose.trim[i]))
                guard trim > 0.005 else { continue }
                let p = pt(centers[i])
                let r = radius(i) * k
                let w = max(small ? 1.1 : 0.8, node.radius * grow * sk * k) * pose.scale[i] * (glowPass ? 1 + 0.8 * node.glow : 1)
                var ring = Path()
                if trim >= 1 { ring.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
                else { ring.addArc(center: p, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(trim)), clockwise: false) }
                c.stroke(ring, with: .color(accent.opacity(glowPass ? bright(i) * 0.55 * node.glow : bright(i))),
                         style: StrokeStyle(lineWidth: w, lineCap: .round))
            }
        }

        if glow {
            // Faint bloom round each ring that fades out softly (stronger round the main one, but still quiet).
            for (i, node) in nodes.enumerated() {
                let p = pt(centers[i]), br = radius(i) * (1.3 + 0.6 * node.glow) * k * min(1, pose.trim[i])
                guard br > 0.5 else { continue }
                let a = 0.12 * node.glow * bright(i)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - br, y: p.y - br, width: br * 2, height: br * 2)),
                         with: .radialGradient(Gradient(stops: [.init(color: accent.opacity(a), location: 0),
                                                                .init(color: accent.opacity(a * 0.35), location: 0.55),
                                                                .init(color: accent.opacity(0), location: 1)]),
                                               center: p, startRadius: 0, endRadius: br))
            }
            ctx.drawLayer { g in
                g.addFilter(.blur(radius: max(1.0, side * (small ? 0.045 : 0.03))))
                drawLinks(g, glowPass: true)
                drawNodes(g, glowPass: true)
            }
        }
        drawLinks(ctx, glowPass: false)
        drawNodes(ctx, glowPass: false)
    }
}

/// The Lanes mark as a vector view, 12–120 pt and up. `animated` adds a slow drift and a pulse that runs
/// from node to node (off under Reduce Motion).
struct LanesMark: View {
    var size: CGFloat = 16
    var animated = false
    var glow = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                    canvas(pose: Self.idlePose(tl.date.timeIntervalSinceReferenceDate))
                }
            } else {
                canvas(pose: LanesBrand.Pose())
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func canvas(pose: LanesBrand.Pose) -> some View {
        Canvas { ctx, sz in
            // The mark itself is a touch larger than the layout frame; the rest of the canvas is room for the glow.
            LanesBrand.draw(ctx, in: CGRect(origin: .zero, size: sz).insetBy(dx: size * 0.27, dy: size * 0.27), pose: pose, glow: glow,
                            compact: size < LanesBrand.compactBelow)
        }
        .padding(-size * 0.35)
    }

    /// Breathing: each node drifts a little on its own slow orbit; a brightness pulse travels around.
    static func idlePose(_ t: Double) -> LanesBrand.Pose {
        var pose = LanesBrand.Pose()
        for i in 0..<3 {
            let ph = Double(i) * 2.1
            pose.centers[i].x += CGFloat(sin(t * 0.9 + ph) * 7 + sin(t * 0.37 + ph * 1.7) * 5)
            pose.centers[i].y += CGFloat(cos(t * 0.8 + ph * 1.3) * 7 + sin(t * 0.53 + ph) * 4)
            let wave = 0.5 + 0.5 * sin(t * 1.6 - Double(i) * 2.094)
            pose.lift[i] = pow(wave, 6) * 0.25
        }
        return pose
    }

    /// Template image for the menu bar (monochrome; macOS tints it): the compact layout, hollow rings and short
    /// chains of dots. `on: false` is dimmer.
    static func menuBarImage(on: Bool = true, height: CGFloat = 16) -> NSImage {
        let img = NSImage(size: NSSize(width: height, height: height), flipped: true) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let box = LanesBrand.compactBox, c0 = LanesBrand.centroid, pull = LanesBrand.compactPull
            let k = rect.width / box.width
            func pt(_ p: CGPoint) -> CGPoint {
                CGPoint(x: (c0.x + (p.x - c0.x) * pull - box.minX) * k, y: (c0.y + (p.y - c0.y) * pull - box.minY) * k)
            }
            let nodes = LanesBrand.nodes
            let ring = max(1.2, rect.width * 0.085)
            for (a, b) in LanesBrand.links {
                let pa = pt(nodes[a].center), pb = pt(nodes[b].center)
                let ra = nodes[a].radius * LanesBrand.compactGrow * k + ring / 2
                let rb = nodes[b].radius * LanesBrand.compactGrow * k + ring / 2
                let dx = pb.x - pa.x, dy = pb.y - pa.y, len = max(hypot(dx, dy), 0.001)
                let t0 = (ra + 1.6) / len, t1 = 1 - (rb + 1.6) / len
                guard t1 > t0 else { continue }
                cg.setFillColor(NSColor.black.withAlphaComponent(on ? 0.8 : 0.5).cgColor)
                for i in 0..<3 {
                    let t = t0 + (t1 - t0) * CGFloat(i) / 2
                    let d = max(1.2, rect.width * 0.075) * (i == 1 ? 0.8 : 1)
                    cg.fillEllipse(in: CGRect(x: pa.x + dx * t - d / 2, y: pa.y + dy * t - d / 2, width: d, height: d))
                }
            }
            for node in nodes {
                let c = pt(node.center), r = node.radius * LanesBrand.compactGrow * k
                let alpha = on ? 0.55 + 0.45 * node.brightness : 0.4 + 0.3 * node.brightness
                cg.setStrokeColor(NSColor.black.withAlphaComponent(alpha).cgColor)
                cg.setLineWidth(ring)
                cg.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Lanes"
        return img
    }
}

/// The wordmark for the top bar: mark + "LANES".
struct LanesWordmark: View {
    var markSize: CGFloat = 16
    var textSize: CGFloat = 16
    var body: some View {
        HStack(spacing: 7) {
            LanesMark(size: markSize)
            Text("LANES").font(Theme.display(textSize, .semibold)).tracking(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lanes")
    }
}

// MARK: - Splash

/// Spring "soft body": three nodes tied to their places and to each other. Nodes drift under smooth noise,
/// now and then one is tugged away and the others follow; links stretch (thinner) and relax (thicker), never break.
final class SplashSim {
    private var pos: [CGPoint]
    private var vel: [CGVector] = Array(repeating: .zero, count: 3)
    private let rest = LanesBrand.nodes.map(\.center)
    private var lastT: Double?
    private(set) var t: Double = 0

    init() {
        // Born close together near the centre, then spring out to their places.
        let c = LanesBrand.centroid
        pos = rest.map { CGPoint(x: c.x + ($0.x - c.x) * 0.55, y: c.y + ($0.y - c.y) * 0.55) }
        // A little spin so they do not fly out in straight lines.
        for i in 0..<3 {
            let dx = rest[i].x - c.x, dy = rest[i].y - c.y
            vel[i] = CGVector(dx: -dy * 0.25, dy: dx * 0.25)
        }
    }

    func step(to now: Double) -> LanesBrand.Pose {
        let dt = min(1.0 / 20, max(0, now - (lastT ?? now)))
        lastT = now
        var left = dt
        while left > 0 {
            let h = min(1.0 / 240, left)
            integrate(CGFloat(h))
            left -= h
            t += h
        }
        return pose()
    }

    private func integrate(_ h: CGFloat) {
        let anchorK: CGFloat = 18, linkK: CGFloat = 30
        // Calm while unfolding, softly springy afterwards: smooth, no twitching.
        let damping: CGFloat = t < 1.0 ? 7 : 4.6
        var force = Array(repeating: CGVector.zero, count: 3)
        for i in 0..<3 {
            // Tie to the resting place.
            force[i].dx += (rest[i].x - pos[i].x) * anchorK
            force[i].dy += (rest[i].y - pos[i].y) * anchorK
            // Smooth noise: a few slow sines per node.
            let ph = Double(i) * 1.9
            force[i].dx += CGFloat(sin(t * 1.3 + ph) + 0.6 * sin(t * 2.7 + ph * 2.3)) * 520
            force[i].dy += CGFloat(cos(t * 1.1 + ph * 1.4) + 0.6 * sin(t * 2.3 + ph)) * 520
        }
        // A tug every 1.6 s, on the next node in turn, away from the centre: the others get pulled along.
        let period = 1.4, start = 1.1, tug = 0.55
        let phase = (t - start).truncatingRemainder(dividingBy: period)
        if t > start, phase < tug {
            let i = Int((t - start) / period) % 3
            let c = LanesBrand.centroid
            let dx = rest[i].x - c.x, dy = rest[i].y - c.y, d = max(hypot(dx, dy), 1)
            let pull = CGFloat(pow(sin(.pi * phase / tug), 2)) * 3600
            force[i].dx += dx / d * pull
            force[i].dy += dy / d * pull
        }
        // Links: springs between every pair, at the resting length.
        for (li, (a, b)) in LanesBrand.links.enumerated() {
            let dx = pos[b].x - pos[a].x, dy = pos[b].y - pos[a].y
            let len = max(hypot(dx, dy), 0.001)
            let f = (len - LanesBrand.restLengths[li]) * linkK
            force[a].dx += dx / len * f; force[a].dy += dy / len * f
            force[b].dx -= dx / len * f; force[b].dy -= dy / len * f
        }
        for i in 0..<3 {
            vel[i].dx += (force[i].dx - vel[i].dx * damping) * h
            vel[i].dy += (force[i].dy - vel[i].dy * damping) * h
            pos[i].x += vel[i].dx * h
            pos[i].y += vel[i].dy * h
        }
    }

    private func pose() -> LanesBrand.Pose {
        var p = LanesBrand.Pose()
        p.centers = pos
        for i in 0..<3 {
            // Each node grows in a beat after the previous one, easing out (no bounce).
            let local = min(1, max(0, (t - Double(i) * 0.14) / 0.55))
            p.scale[i] = CGFloat(1 - pow(1 - local, 3))
            // Glows a little brighter while it moves fast.
            let speed = hypot(vel[i].dx, vel[i].dy)
            p.lift[i] = min(0.2, Double(speed) / 3000)
        }
        // Links lag behind: they bend against the relative motion of their ends.
        for (li, (a, b)) in LanesBrand.links.enumerated() {
            let rel = CGVector(dx: vel[b].dx - vel[a].dx, dy: vel[b].dy - vel[a].dy)
            let dx = pos[b].x - pos[a].x, dy = pos[b].y - pos[a].y, len = max(hypot(dx, dy), 1)
            p.bend[li] = max(-34, min(34, (rel.dx * -dy + rel.dy * dx) / len * -0.035))
        }
        // Links grow out of the rings and meet in the middle once the rings are in.
        let r = min(1, max(0, (t - 0.45) / 0.6))
        p.reach = CGFloat(1 - pow(1 - r, 3))
        return p
    }
}

/// The three intro animations the owner is choosing between (app menu → «Заставка»).
enum SplashStyle: Int, CaseIterable {
    /// Soft-body springs: the rings drift, one is tugged now and then and the links stretch and bend but never break.
    case spring = 1
    /// The rings draw themselves, the dot chains grow out of them, then a signal runs along the dots.
    case assemble = 2
    /// The whole mark fades in; a pulse of light passes from ring to ring and along the dots.
    case pulse = 3

    static let key = "splashStyle"
    static var current: SplashStyle { SplashStyle(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .spring }
    var title: String {
        switch self {
        case .spring: return "Вариант 1 · пружинящие связи"
        case .assemble: return "Вариант 2 · сборка и сигнал"
        case .pulse: return "Вариант 3 · проявление и пульс"
        }
    }

    static func ease(_ x: Double) -> CGFloat { let v = min(1, max(0, x)); return CGFloat(1 - pow(1 - v, 3)) }

    /// Frame of the scripted styles at `t` seconds.
    func pose(_ t: Double) -> LanesBrand.Pose {
        var p = LanesBrand.Pose()
        switch self {
        case .spring:
            break
        case .assemble:
            for i in 0..<3 {
                p.trim[i] = Self.ease((t - 0.1 - Double(i) * 0.18) / 0.75)
                p.lift[i] = t > 1.6 ? 0.12 * (0.5 + 0.5 * sin((t - 1.6) * 2.2 - Double(i) * 1.2)) : 0
            }
            p.reach = Self.ease((t - 0.75) / 0.7)
            p.dashPhase = CGFloat(max(0, t - 1.2) * 70)
            let d = Self.ease((t - 1.4) / 1.0)
            for i in 0..<3 {
                p.centers[i].x += CGFloat(sin(t * 0.9 + Double(i) * 2.1) * 6) * d
                p.centers[i].y += CGFloat(cos(t * 0.8 + Double(i) * 1.7) * 6) * d
            }
        case .pulse:
            let a = Self.ease(t / 0.8)
            for i in 0..<3 { p.scale[i] = 0.86 + 0.14 * a }
            p.linkOpacity = Double(Self.ease((t - 0.35) / 0.6))
            p.dashPhase = CGFloat(t * 55)
            // A pulse of light goes round: left → top right → bottom.
            let period = 0.9
            if t > 0.7 {
                let k = (t - 0.7) / period
                let i = Int(k) % 3, f = k - floor(k)
                p.lift[i] = 0.35 * sin(.pi * f)
            }
        }
        return p
    }
}

/// Welcome shown while the app loads: the mark comes alive (soft-body springs), "LANES" fades in under it.
/// Stays at least `minDuration`, fades out once `isReady` (or after `maxDuration` regardless), then calls `onDone`.
struct SplashView: View {
    var isReady: Bool
    var onDone: () -> Void
    // Short when the app is ready at once: long enough for the mark to come alive and the name to show.
    static let minDuration = 1.5
    static let maxDuration = 4.5
    static let fadeOut = 0.6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var style: SplashStyle = .current
    @State private var sim = SplashSim()
    @State private var start = Date()
    @State private var ready = false
    @State private var minPassed = false
    @State private var leaving = false
    @State private var wordmark = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(colors: [LanesBrand.accent.opacity(0.04), .clear], center: .center, startRadius: 0, endRadius: 360)
            VStack(spacing: 26) {
                Group {
                    if reduceMotion {
                        LanesMark(size: 150)
                    } else {
                        TimelineView(.animation) { tl in
                            Canvas { ctx, size in
                                let pose = style == .spring ? sim.step(to: tl.date.timeIntervalSinceReferenceDate)
                                                            : style.pose(tl.date.timeIntervalSince(start))
                                LanesBrand.draw(ctx, in: CGRect(origin: .zero, size: size).insetBy(dx: 110, dy: 110), pose: pose, compact: false)
                            }
                        }
                        // Wide margin: nodes drift and get tugged, and the glow spreads well past the mark.
                        .frame(width: 370, height: 370)
                        .padding(-110)
                    }
                }
                .frame(width: 150, height: 150)
                .opacity(style == .pulse && !reduceMotion ? (appeared ? 1 : 0) : 1)
                .scaleEffect(leaving && !reduceMotion ? 1.05 : 1)
                .blur(radius: leaving && !reduceMotion ? 6 : 0)
                Text("LANES")
                    .font(Theme.display(30, .semibold)).tracking(9)
                    .foregroundStyle(Theme.text)
                    .opacity(wordmark ? 1 : 0)
                    .offset(y: wordmark || reduceMotion ? 0 : 6)
            }
            .offset(y: -10)
        }
        .opacity(leaving ? 0 : 1)
        .allowsHitTesting(!leaving)
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Lanes загружается"))
        .onChange(of: isReady, initial: true) { _, r in ready = r; check() }
        .onAppear {
            start = Date()
            withAnimation(.easeOut(duration: 0.8)) { appeared = true }
            withAnimation(.easeOut(duration: 0.6).delay(reduceMotion ? 0.1 : (style == .assemble ? 0.8 : 0.45))) { wordmark = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.minDuration) { minPassed = true; check() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.maxDuration) { finish() }
        }
    }

    private func check() { if minPassed && ready { finish() } }

    private func finish() {
        guard !leaving else { return }
        withAnimation(.easeInOut(duration: Self.fadeOut)) { leaving = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeOut) { onDone() }
    }
}

private struct LanesSplashVisibleKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True while the launch splash covers the window (the onboarding tour waits for it).
    var lanesSplashVisible: Bool {
        get { self[LanesSplashVisibleKey.self] }
        set { self[LanesSplashVisibleKey.self] = newValue }
    }
}

/// Covers the view with `SplashView` once per launch (not again when the window is reopened or the language changes).
struct LanesSplashModifier: ViewModifier {
    var isReady: Bool
    private static var played = false
    @State private var shown = !LanesSplashModifier.played
    /// Bumped to replay the splash from the menu (style preview); rebuilds the splash from its first frame.
    @State private var run = 0
    @State private var style = SplashStyle.current
    static let replay = Notification.Name("LanesReplaySplash")

    func body(content: Content) -> some View {
        content
            .environment(\.lanesSplashVisible, shown)
            .overlay {
                if shown {
                    SplashView(isReady: isReady || run > 0, style: style) {
                        Self.played = true
                        shown = false
                    }
                    .id(run)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: Self.replay)) { note in
                style = (note.object as? SplashStyle) ?? .current
                run += 1
                shown = true
            }
    }
}

extension View {
    /// Launch splash over this view; `isReady` says the app has loaded (e.g. the helper answered or is absent).
    func lanesSplash(isReady: Bool) -> some View { modifier(LanesSplashModifier(isReady: isReady)) }
}

private struct ScreenActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// False on the screens RootView keeps alive but hidden; endless animations pause there.
    var screenActive: Bool {
        get { self[ScreenActiveKey.self] }
        set { self[ScreenActiveKey.self] = newValue }
    }
}
