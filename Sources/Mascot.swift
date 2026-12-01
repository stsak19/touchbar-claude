import Cocoa
import QuartzCore

// The mascot is built only from rectangles (same idea as the Codrops article), in a
// 1-unit grid where the body spans x 6...100 and the feet touch the ground at y = 84.
// Everything is drawn procedurally every frame from the current mood + elapsed time.

enum Mood: String { case idle, working, waiting, done }

struct ArmPose { var dx: CGFloat = 0; var dy: CGFloat = 0; var rot: CGFloat = 0 }
enum EyeStyle { case normal, focused, happy, closed, dizzy, angry, hidden, emoji }

struct Pose {
    var gx: CGFloat = 0, gy: CGFloat = 0
    var bodyDX: CGFloat = 0, bodyDY: CGFloat = 0, bodyRot: CGFloat = 0, bodySY: CGFloat = 1
    var bodySX: CGFloat = 1       // squeezes body, arms and legs towards the middle (turning round)
    var eyeDX: CGFloat = 0, eyeDY: CGFloat = 0, blink: CGFloat = 1, eyes: EyeStyle = .normal
    var eyeGrow: CGFloat = 0      // .emoji: 0 the usual small eyes ... 1 big round emoji eyes
    var look: CGFloat = 0         // .emoji: where the pupils point, -1 left ... 1 right
    var lArm = ArmPose(), rArm = ArmPose()
    var legRot: [CGFloat] = [0, 0, 0, 0]
    var legSY: [CGFloat] = [1, 1, 1, 1]
    var legLift: [CGFloat] = [0, 0, 0, 0]
    var rArmHidden = false
    var rArmReach: CGFloat = 0    // extra arm length out to the right (the arm stays rooted in the body)
    var legUpperDX: CGFloat = 0
    var legHipPivot = false       // walking: legs swing from the hip (and get clipped by the ground)   // two-part legs: feet stay planted, the upper part sways with the body
}

struct Scene {
    var mood: Mood
    var t: Double          // seconds since this mood started
    var title: String
    var subtitle: String
    var play: Play? = nil  // a reaction to your taps, drawn instead of the mood's animation
    var typing: Double = 0 // 0...1: you're typing in Claude's window (big emoji eyes)
    var typingT: Double = 0 // seconds since this burst of typing started
}

// MARK: - Play (taps while Claude is idle or done)

enum PlayKind {
    case wave, jump, spin, heart, giggle   // one tap: a random one of these
    case dizzy                             // three or more quick taps
    case sleep, wake                       // naps after a while alone; a tap wakes him
    case follow                            // walks after your finger as it slides along the bar

    static let reactions: [PlayKind] = [.wave, .jump, .spin, .heart, .giggle]

    /// nil: lasts until something ends it (a nap).
    var duration: Double? {
        switch self {
        case .wave: return 1.5
        case .jump: return 1.0
        case .spin: return 1.1
        case .heart: return 1.7
        case .giggle: return 1.4
        case .dizzy: return 2.6
        case .sleep, .follow: return nil
        case .wake: return 1.0
        }
    }
}

struct Play {
    var kind: PlayKind
    var t: Double          // seconds since it started
    var x: CGFloat? = nil  // where he stands (his gx), when play moves him (following)
    var walk: CGFloat = 0  // following: -1...1, how fast he's walking and which way
    var run: CGFloat = 0   // following: 0...1, how much the walk has turned into a sprint
    var phase: Double = 0  // following: stride phase (radians), sped up while running
}

// MARK: - Geometry & palette

private enum G {
    // Same proportions as the reference (Codrops article): one ~11-unit "pixel" grid.
    // Outer legs line up with the body's edges; arms are leg-width blocks on each side.
    static let body = CGRect(x: 11, y: 0, width: 85, height: 60)
    // Hands are 22x22 squares centred on the body edge: at rest half is tucked inside the
    // body (11 wide showing); when an arm moves, the whole square swings out.
    static let lArm = CGRect(x: 0, y: 22, width: 22, height: 22)
    static let rArm = CGRect(x: 85, y: 22, width: 22, height: 22)
    static let lPivot = CGPoint(x: 11, y: 33)
    static let rPivot = CGPoint(x: 96, y: 33)
    static let eyeX: [CGFloat] = [20, 76]
    static let eyeY: CGFloat = 12, eyeSize: CGFloat = 11
    static let legX: [CGFloat] = [11, 32, 64, 85]
    static let legW: CGFloat = 11, hip: CGFloat = 60, ground: CGFloat = 86
    static let bodyPivot = CGPoint(x: 53.5, y: 60)
    // vertical units visible in the bar: -21 ... 89
    static let viewTop: CGFloat = -21, viewUnits: CGFloat = 110
}

private func rgb(_ v: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

private enum C {
    static let clay = rgb(0xD97757)
    static let eye = rgb(0x2A1B16)
    static let wood = rgb(0x8A5A3B)
    static let steel = rgb(0xA7AFB8)
    static let steelDark = rgb(0x7D858F)
    static let brick = rgb(0xC9B8A6)
    static let brickNew = rgb(0xF0DCC4)
    static let pole = rgb(0xD9D4CB)
    static let gold = rgb(0xF2C14E)
    static let ink = rgb(0x1E1E1E)
    static let flagDark = rgb(0x4A4A4A)   // visible on the black Touch Bar
    static let paper = rgb(0xF4F1EA)
    static let confetti: [CGColor] = [0xD97757, 0xF2C14E, 0x6FB7E8, 0x8BD17C, 0xE86FA8, 0xF4F1EA].map(rgb)
}

// MARK: - Easing / helpers (GSAP-style)

private func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp01((t - a) / (b - a)) }
private func power2Out(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
private func power2InOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
private func power3In(_ x: Double) -> Double { x * x * x }
private func backOut(_ x: Double) -> Double { let c = 1.9; return 1 + (c + 1) * pow(x - 1, 3) + c * pow(x - 1, 2) }
private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func rad(_ deg: CGFloat) -> CGFloat { deg * .pi / 180 }
private func fmod(_ a: Double, _ b: Double) -> Double { let r = a.truncatingRemainder(dividingBy: b); return r < 0 ? r + b : r }

/// Tiny deterministic RNG so particles look random but stay stable frame to frame.
private struct LCG {
    var s: UInt64
    init(_ seed: Int) { s = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 1013904223) | 1 }
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double((s >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }
    /// The first value from this seed (for one-off flicker).
    var nextValue: Double { var r = self; return r.next() }
}

// MARK: - Poses per mood

private func breathe(_ p: inout Pose, _ t: Double) {
    let b = sin(t * 2 * .pi / 2.8)
    p.bodySY = 1 + 0.02 * CGFloat(b)
    p.lArm.dy -= 0.7 * CGFloat(b)
    p.rArm.dy -= 0.7 * CGFloat(b)
}

private func blink(_ p: inout Pose, _ t: Double) {
    let bt = fmod(t, 3.7)
    if bt > 3.56 || (Int(t / 3.7) % 3 == 2 && bt > 3.30 && bt < 3.42) { p.blink = 0.15 }
}

/// Lean left (k < 0) or right (k > 0): eyes, body and legs move in one beat.
private func lean(_ p: inout Pose, _ k: Double) {
    let a = CGFloat(abs(k)), s: CGFloat = k < 0 ? -1 : 1
    p.eyeDX += 3 * s * a
    p.bodyRot += 3 * s * a
    p.bodyDX += 3 * s * a
    p.bodyDY -= 5 * a
    let rot: [CGFloat] = k < 0 ? [-7, -8, -8, -9] : [9, 8, 8, 7]
    let sy: [CGFloat] = k < 0 ? [0.35, 0.3, 0.2, 0.15] : [0.15, 0.2, 0.3, 0.35]
    for i in 0..<4 { p.legRot[i] += rot[i] * a; p.legSY[i] += sy[i] * a }
}

// Idle, based on the "Walking Claude" clip: look around (lean left, lean right), look down,
// a small hop, then a crouched scuttle to the right where the lowered body pushes the legs
// into the ground clip so only stubs show. Then the same on the other side, walking back.
private let walkDistance: CGFloat = 70
private let lookDuration = 3.4     // lean L, lean R, settle, look down, hop
private let walkDuration = 1.5
private let restDuration = 0.6      // short pause before looking around (walk starts at 4 s)
private let restAfterWalk = 1.8    // breathe and blink after arriving
private let idleHalf = restDuration + lookDuration + walkDuration + restAfterWalk
private let idleLoop = idleHalf * 2

private func power3InOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
private func sineOut(_ x: Double) -> Double { sin(x * .pi / 2) }
private func power1InOut(_ x: Double) -> Double { power2InOut(x) * 0.5 + x * 0.5 }

private func idlePose(_ t: Double) -> Pose {
    var p = Pose()
    let lt = fmod(t, idleLoop)
    let goingBack = lt >= idleHalf
    let u = goingBack ? lt - idleHalf : lt        // time within this half
    let dir: CGFloat = goingBack ? -1 : 1         // walking direction for this half
    let startX: CGFloat = goingBack ? walkDistance : 0
    p.gx = startX

    if u < restDuration {
        // Quiet moment: breathe and blink.
        breathe(&p, u)
        blink(&p, t)
        return p
    }
    let v = u - restDuration
    if v < lookDuration {
        // Lean left, hold; lean right, hold; settle with eyes down; hop.
        var k = 0.0
        if v < 1.0 { k = -power2Out(seg(v, 0, 0.35)) }
        else if v < 2.0 { k = lerp(-1, 1, power2InOut(seg(v, 1.0, 1.35))) }
        else { k = 1 - power2Out(seg(v, 2.0, 2.3)) }
        lean(&p, k)
        if v < 2.3 { blink(&p, t) }
        if v >= 2.3 { p.eyeDY = CGFloat(4 * power2Out(seg(v, 2.3, 2.45))) }  // look down
        if v >= 2.55 && v < 2.65 {                                           // crouch, gathering
            let c = power3In(seg(v, 2.55, 2.65))
            p.bodyDY = CGFloat(8 * c); p.lArm.dy = CGFloat(4 * c); p.rArm.dy = CGFloat(4 * c)
        } else if v >= 2.65 && v < 3.15 {                                    // the hop
            let h = v < 2.9 ? sineOut(seg(v, 2.65, 2.9)) : 1 - power3In(seg(v, 2.9, 3.15))
            p.gy = CGFloat(-14 * h)
            p.gx += dir * CGFloat(6 * seg(v, 2.65, 3.15))
        } else if v >= 3.15 {                                                // land low into the walk
            let c = power2Out(seg(v, 3.15, 3.4))
            p.gx += dir * 6
            p.bodyDY = CGFloat(9 * c); p.lArm.dy = CGFloat(-2 * c); p.rArm.dy = CGFloat(-2 * c)
            p.legHipPivot = true
            p.eyeDY = CGFloat(4 * (1 - c))
            p.eyeDX = 4 * dir * CGFloat(c)
        }
        return p
    }
    // Crouched scuttle: the body stays low, legs swing from the hip in alternating pairs.
    let w = v - lookDuration
    if w < walkDuration {
        let prog = power1InOut(seg(w, 0, walkDuration - 0.2))
        p.gx += dir * (6 + (walkDistance - 6) * CGFloat(prog))
        p.legHipPivot = true
        let phase = w / 0.26 * 2 * .pi
        let standUp = seg(w, walkDuration - 0.2, walkDuration)
        let low = 9 * (1 - power2Out(standUp))
        p.bodyDY = CGFloat(low + 1.5 * abs(sin(phase)) * (1 - standUp))
        p.eyeDX = 4 * dir
        for i in 0..<4 {
            let s = sin(phase + (i % 2 == 0 ? 0 : .pi)) * (1 - standUp)
            // Alternate pairs: one pair lifts clear of the ground while the other is planted.
            // (The legs reach below the ground while crouched, so lift from the crouch depth.)
            let up: CGFloat = s > 0.15 ? 7 : 0
            p.legLift[i] = CGFloat(low) + up
        }
        p.lArm.dy = CGFloat(-2 * (1 - standUp)); p.rArm.dy = p.lArm.dy
    } else {
        p.gx = startX + dir * walkDistance
        breathe(&p, w - walkDuration)
        blink(&p, t)
    }
    return p
}

private let hammerPeriod = 0.72
private let hammerImpact = 0.58

private func hammerAngle(_ u: Double) -> Double {
    if u < 0.34 { return lerp(95, -35, power2Out(u / 0.34)) }               // wind up
    if u < 0.48 { return -35 - 5 * sin(.pi * (u - 0.34) / 0.14) }           // anticipation
    if u < hammerImpact { return lerp(-35, 95, power3In((u - 0.48) / 0.10)) } // strike
    return 95 - 10 * sin(.pi * (u - hammerImpact) / (hammerPeriod - hammerImpact)) // rebound
}

private func workingPose(_ t: Double) -> Pose {
    var p = Pose()
    let u = fmod(t, hammerPeriod)
    let ang = hammerAngle(u)
    p.rArm.rot = CGFloat(ang)
    p.bodyRot = CGFloat((ang - 30) / 65 * 2.5)
    p.bodyDX = CGFloat((ang - 30) / 65 * 1.5)
    if u >= hammerImpact {
        let k = 1 - (u - hammerImpact) / (hammerPeriod - hammerImpact)
        p.bodySY = 1 - 0.05 * CGFloat(k)
        p.lArm.dy = 2 * CGFloat(k)
    }
    p.eyes = .normal                 // eyes fully open while working
    p.eyeDX = 3
    p.rArmReach = 11                 // hammer arm is longer: reaches a full square out of the body
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.8 }
    return p
}

// Working alternates: a few hammer strikes on the wall, then a welding job. For the weld a
// steel post drops in, the mask lands on his head, he pulls it down, welds a seam up the post
// (bright flickering arc, spark spray, glowing bead cooling behind the torch), lifts the mask.
private let hammerStrikes = 4
private let hammerSpan = Double(hammerStrikes) * hammerPeriod
private let weldSpan = 5.2
private let workLoop = hammerSpan + weldSpan
private let arcOn = 1.0, arcOff = 4.2               // the arc burns between these (weld time)
private let seamBottom: CGFloat = 66, seamTop: CGFloat = 44, seamX: CGFloat = 127

/// Splits working time into the hammer's own clock (held while welding, so the wall and the
/// hammer pick up where they left off) and the time into the current weld, if welding.
private func workClock(_ t: Double) -> (hammer: Double, weld: Double?) {
    let cycle = (t / workLoop).rounded(.down)
    let local = t - cycle * workLoop
    if local < hammerSpan { return (cycle * hammerSpan + local, nil) }
    return (cycle * hammerSpan + hammerSpan, local - hammerSpan)
}

/// Where the torch tip is (world space): climbing the seam while the arc burns.
private func weldTip(_ w: Double) -> CGPoint {
    let s = CGFloat(seg(w, arcOn, arcOff))
    let jitter = w > arcOn && w < arcOff ? CGFloat(sin(w * 41)) * 0.6 : 0
    return CGPoint(x: seamX + jitter, y: seamBottom - (seamBottom - seamTop) * s)
}

/// How far the mask is pulled down over his face: 0 flipped up ... 1 down.
private func maskDown(_ w: Double) -> Double {
    power2InOut(seg(w, 0.55, 0.8)) - power2InOut(seg(w, 4.5, 4.75))
}

private func weldPose(_ w: Double) -> Pose {
    var p = Pose()
    breathe(&p, w)
    // Crouch to the job, stand back up at the end (arm swings back to the hammer's rest).
    let c = power2InOut(seg(w, 0, 0.35)) * (1 - power2InOut(seg(w, 4.9, 5.2)))
    p.bodyDY = CGFloat(8 * c)
    if w > arcOn && w < arcOff { p.bodyDX += CGFloat(sin(w * 31)) * 0.3 }   // steady hand, mostly
    p.rArmReach = 11
    // Aim the torch: rotate the arm towards the tip, then slide it so the nozzle lands exactly there.
    let tip = weldTip(w)
    let tx = tip.x - p.bodyDX, ty = tip.y - p.bodyDY
    let o = CGPoint(x: 35, y: -0.5)                 // nozzle, from the shoulder pivot, in arm space
    let ang = atan2(ty - G.rPivot.y, tx - G.rPivot.x) - atan2(o.y, o.x)
    let rx = o.x * cos(ang) - o.y * sin(ang), ry = o.x * sin(ang) + o.y * cos(ang)
    p.rArm.rot = CGFloat(lerp(95, Double(ang * 180 / .pi), c))
    p.rArm.dx = (tx - G.rPivot.x - rx) * CGFloat(c)
    p.rArm.dy = (ty - G.rPivot.y - ry) * CGFloat(c)
    // Left hand goes up to the mask to pull it down, and again to flip it up.
    let h = max(power2Out(seg(w, 0.35, 0.6)) * (1 - power2InOut(seg(w, 0.8, 1.0))),
                power2Out(seg(w, 4.3, 4.5)) * (1 - power2InOut(seg(w, 4.75, 4.95))))
    p.lArm.dx += CGFloat(9 * h)
    p.lArm.dy -= CGFloat(30 * h)
    // Eyes on the work: down at the post before the mask drops, and again after.
    p.eyeDX = 3; p.eyeDY = CGFloat(2 * c)
    blink(&p, w)
    for i in 0..<4 { p.legRot[i] = 0 }
    return p
}

private func waitingPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    blink(&p, t)
    p.eyeDY = -2
    // Shrug: both hands fully out (whole 22x22 squares, touching the body). They pop up with
    // the shoulders, hang there a beat, then drop with a little overshoot bounce and rest.
    let u = fmod(t, 1.6)
    var lift = 0.0                                   // + = up
    if u < 0.14 { lift = power2Out(u / 0.14) }                                    // quick pop up
    else if u < 0.55 { lift = 1 }                                                 // hold the shrug
    else if u < 0.68 { lift = lerp(1, -0.45, power3In(seg(u, 0.55, 0.68))) }      // drop
    else if u < 0.84 { lift = lerp(-0.45, 0.15, power2Out(seg(u, 0.68, 0.84))) }  // bounce back up
    else if u < 0.96 { lift = lerp(0.15, 0, power2InOut(seg(u, 0.84, 0.96))) }    // settle
    p.lArm.dx = -11
    p.rArm.dx = 11
    let handsLower: CGFloat = 9                      // whole shrug sits lower on the body
    p.lArm.dy += handsLower - CGFloat(8 * lift)
    p.rArm.dy += handsLower - CGFloat(8 * lift)
    p.bodyDY -= CGFloat(3 * max(0, lift))            // shoulders come up with the hands
    p.eyeDY -= CGFloat(1 * max(0, lift))
    return p
}

private let celebrateDuration = 3.0   // three full stomp cycles (24 frames x 125 ms)
private let stompFrame = 0.125

private func stompPose(_ f: Int) -> Pose {
    var p = Pose()
    p.eyes = .happy
    let m: CGFloat = f >= 4 ? -1 : 1     // frames 4...7 mirror 0...3
    switch f % 4 {
    case 0:
        p.bodyRot = -6 * m; p.bodyDX = -3 * m
        if m > 0 { p.lArm.rot = 70; p.rArm.rot = 10; p.legLift = [0, 0, 6, 6] }
        else { p.rArm.rot = -70; p.lArm.rot = -10; p.legLift = [6, 6, 0, 0] }
    case 1:
        p.gy = -11; p.bodySY = 1.04; p.lArm.rot = 78; p.rArm.rot = -78
    case 2:
        p.gy = -4; p.lArm.rot = 50; p.rArm.rot = -50
    default:
        p.bodySY = 0.92; p.lArm.rot = 20; p.rArm.rot = -20
    }
    return p
}

// Flag waver, matched to the reference clip: the pole always stays vertical and the flag is
// a sequence of drawn poses (edge-on, streaming right, streaming left, up-left), one per
// 80 ms. The hand pulls against the flag, the body sways opposite to it (feet planted), and
// the low left hand drops when the body shifts left. The first three poses (the flag rising)
// play once, then the loop repeats.
private let flagFrame = 0.08
private enum FlagShape { case limp, half, edge, right, left, leftHigh }
private struct FlagKey { let shape: FlagShape; let sway: CGFloat; let hand: CGFloat; let lhand: CGFloat }
private let flagRise: [FlagKey] = [
    FlagKey(shape: .limp, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .half, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: -2, hand: -1, lhand: 0),
]
private let flagLoop: [FlagKey] = [
    FlagKey(shape: .right, sway: -5, hand: -3, lhand: 4),
    FlagKey(shape: .right, sway: -5, hand: -4, lhand: 4),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 3, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 4, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 4, hand: 5, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 0, hand: 5, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
]

private func flagKey(_ tf: Double) -> FlagKey {
    let step = Int(tf / flagFrame)
    return step < flagRise.count ? flagRise[step] : flagLoop[(step - flagRise.count) % flagLoop.count]
}

private func flagPose(_ tf: Double) -> Pose {
    var p = Pose()
    let k = flagKey(tf)
    p.eyes = .happy
    p.rArmHidden = true
    p.bodyDX = k.sway
    p.legUpperDX = k.sway
    p.lArm.dx = -11                            // left hand fully out: the whole 22x22 square
    p.lArm.dy = 10 + k.lhand
    return p
}

/// Flag cells for a pose as (column, row): column 0 is the pole, negative is left;
/// row 0 is level with the top of the pole and rows grow downwards. Outlines traced from
/// the reference clip (cells are ~0.4 of a leg wide, the flag ~11 cells across).
private func flagCells(_ shape: FlagShape) -> [(Int, Int)] {
    var cells: [(Int, Int)] = []
    func column(_ c: Int, _ top: Int, _ bottom: Int, ragged: Bool = false) {
        guard bottom >= top else { return }
        for r in top...bottom where !(ragged && (r - top) % 2 == 1) { cells.append((c, r)) }
    }
    switch shape {
    case .limp:                                    // hanging down the pole
        column(1, 0, 4)
        column(2, 1, 5, ragged: true)
    case .half:                                    // lifting out to the right, still drooping
        for c in 1...5 { column(c, c / 2, c / 2 + 3, ragged: c == 5) }
    case .edge:                                    // turning through: a stub left, bulk right
        column(-1, 0, 3)
        for c in 1...4 { column(c, c / 3, 5 - c / 2, ragged: c == 4) }
    case .right:                                   // streaming right, sloping down to the tip
        for c in 1...7 { let top = max(0, (c - 2) / 2); column(c, top, top + 3, ragged: c == 7) }
    case .left:                                    // streaming left, the far end curling down
        for c in 1...6 {
            let top = c <= 4 ? 0 : c - 4
            let bottom = c <= 3 ? 3 : c
            column(-c, top, bottom, ragged: c == 6)
        }
    case .leftHigh:                                // whipped up-left, far end flicked up a row
        for c in 1...7 {
            let top = c >= 4 ? -1 : 0
            let bottom = c <= 3 ? 4 : 3
            column(-c, top, bottom, ragged: c == 7)
        }
    }
    return cells
}

// MARK: - Play poses (u = seconds since the reaction started)

/// Wave: the right hand pops up beside his head and wags, body leaning into it.
private func wavePose(_ u: Double) -> Pose {
    var p = Pose()
    breathe(&p, u)
    p.eyes = .happy
    let up = power2Out(seg(u, 0, 0.18)) * (1 - power2InOut(seg(u, 1.25, 1.5)))
    let wag = sin((u - 0.18) * 2 * .pi / 0.36) * seg(u, 0.12, 0.28) * (1 - seg(u, 1.05, 1.25))
    p.rArm.dx = CGFloat(11 * up + 3 * wag)
    p.rArm.dy = CGFloat(-30 * up)
    p.rArm.rot = CGFloat(-18 * wag)
    p.bodyRot = CGFloat(-2 * up + 1.5 * wag)
    p.eyeDX = CGFloat(2 * up)
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.6 }
    return p
}

/// Jump: crouch, spring up with both hands flung out, land with a squash.
private func jumpPose(_ u: Double) -> Pose {
    var p = Pose()
    if u < 0.16 {
        let c = power2Out(seg(u, 0, 0.16))
        p.bodyDY = CGFloat(8 * c); p.lArm.dy = CGFloat(4 * c); p.rArm.dy = p.lArm.dy
        p.eyeDY = CGFloat(2 * c)
    } else if u < 0.7 {
        let k = seg(u, 0.16, 0.7)
        let h = k < 0.5 ? sineOut(k * 2) : 1 - power3In((k - 0.5) * 2)
        p.gy = CGFloat(-9 * h)
        p.bodySY = 1 + 0.05 * CGFloat(h)
        p.eyes = .happy
        p.lArm.dx = CGFloat(-5 * h); p.rArm.dx = CGFloat(5 * h)
        p.lArm.dy = CGFloat(-6 * h); p.rArm.dy = p.lArm.dy
        for i in 0..<4 { p.legLift[i] = CGFloat(3 * h) }
    } else {
        let k = seg(u, 0.7, 1.0)
        let sq = sin(k * .pi) * (1 - k)
        p.bodySY = 1 - 0.05 * CGFloat(sq)
        p.bodyDY = CGFloat(3 * sq)
        p.eyes = .happy
    }
    return p
}

/// Spin: a little hop while he turns all the way round (squeezed flat side-on, no eyes from behind).
private func spinPose(_ u: Double) -> Pose {
    var p = Pose()
    let k = power2InOut(seg(u, 0.08, 0.92))
    let a = k * 2 * .pi
    p.bodySX = CGFloat(max(0.16, abs(cos(a))))
    p.eyeDX = CGFloat(-6 * sin(a))
    if cos(a) < 0 { p.eyes = .hidden }
    if u > 0.92 { p.eyes = .happy }
    let h = sin(k * .pi)
    p.gy = CGFloat(-3 * h)
    p.lArm.dy = CGFloat(-2 * h); p.rArm.dy = p.lArm.dy
    for i in 0..<4 { p.legLift[i] = CGFloat(3 * h) }
    return p
}

/// Heart: a bashful sway with happy eyes while a heart floats up (drawn by the renderer).
private func heartPose(_ u: Double) -> Pose {
    var p = Pose()
    breathe(&p, u)
    p.eyes = .happy
    let k = power2Out(seg(u, 0, 0.2)) * (1 - power2InOut(seg(u, 1.4, 1.7)))
    lean(&p, 0.45 * sin(u * 2 * .pi / 0.85) * k)
    p.lArm.dy -= CGFloat(3 * k); p.rArm.dy -= CGFloat(3 * k)
    return p
}

/// Giggle: tickled, he doubles up and shakes, arms flapping.
private func gigglePose(_ u: Double) -> Pose {
    var p = Pose()
    p.eyes = .happy
    let k = seg(u, 0, 0.1) * (1 - seg(u, 1.2, 1.4))
    let shake = sin(u * 2 * .pi * 6) * k * 0.5
    p.bodyDX = CGFloat(2.5 * shake)
    p.bodyRot = CGFloat(3 * shake)
    p.bodySY = 1 - CGFloat(0.04 * abs(shake))
    p.bodyDY = CGFloat(3 * k)
    p.lArm.dx = CGFloat(-3 * k); p.rArm.dx = CGFloat(3 * k)
    p.lArm.dy = CGFloat(-3 * shake); p.rArm.dy = CGFloat(3 * shake)
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.7 }
    return p
}

private let dizzyFor = 1.6     // then a short grumpy stomp

/// Dizzy: wobbling round in circles with X eyes, then a grumpy little stomp.
private func dizzyPose(_ u: Double) -> Pose {
    var p = Pose()
    if u < dizzyFor {
        let k = seg(u, 0, 0.15) * (1 - seg(u, dizzyFor - 0.2, dizzyFor))
        let a = u * 2 * .pi * 1.6
        p.eyes = .dizzy
        p.bodyRot = CGFloat(3 * sin(a) * k)
        p.bodyDX = CGFloat(1.5 * sin(a) * k)
        p.bodyDY = CGFloat(1 * (1 + cos(a)) * k)
        p.lArm.dy = CGFloat(3 * sin(a + 1) * k); p.rArm.dy = CGFloat(3 * sin(a + 2.5) * k)
        for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.8 }
        return p
    }
    let v = u - dizzyFor
    let puff = power2Out(seg(v, 0, 0.15))
    p.eyes = .angry
    p.bodySY = 1 + 0.04 * CGFloat(puff)
    p.lArm.dx = CGFloat(-11 * puff); p.rArm.dx = CGFloat(11 * puff)   // hands on hips
    p.lArm.dy = CGFloat(10 * puff); p.rArm.dy = p.lArm.dy
    let stomp = v > 0.25 && v < 0.55 ? sin(seg(v, 0.25, 0.55) * .pi) : 0
    p.legLift[2] = CGFloat(4 * stomp); p.legLift[3] = p.legLift[2]
    p.bodyRot = CGFloat(-2 * stomp)
    if v >= 0.55 && v < 0.68 { p.bodySY -= 0.06 }   // the stamp
    return p
}

/// Nap: sinks into a crouch, eyes droop shut, then slow sleepy breathing.
private func sleepPose(_ u: Double) -> Pose {
    var p = Pose()
    let k = power2InOut(seg(u, 0, 0.9))
    let b = sin(u * 2 * .pi / 3.2) * seg(u, 0.9, 1.4)
    let low = 9 * k
    p.bodyDY = CGFloat(low)
    p.legHipPivot = true
    for i in 0..<4 { p.legLift[i] = CGFloat(low) }
    p.bodySY = 1 + 0.03 * CGFloat(b)
    p.lArm.dy = CGFloat(3 * k - b); p.rArm.dy = p.lArm.dy
    p.eyeDY = CGFloat(2 * k)
    if u < 0.9 { p.blink = CGFloat(1 - 0.85 * k) } else { p.eyes = .closed }
    return p
}

/// Waking up: eyes snap open, a startled hop out of the crouch, then he stands.
private func wakePose(_ u: Double) -> Pose {
    var p = Pose()
    let low = 9 * (1 - power2Out(seg(u, 0.12, 0.45)))
    p.bodyDY = CGFloat(low)
    p.legHipPivot = true
    for i in 0..<4 { p.legLift[i] = CGFloat(low) }
    if u < 0.12 { p.eyes = .closed; p.eyeDY = 2 }
    else { p.eyeDY = CGFloat(-2 * (1 - seg(u, 0.5, 0.9))) }
    if u >= 0.12 && u < 0.5 {
        let h = sin(seg(u, 0.12, 0.5) * .pi)
        p.gy = CGFloat(-4 * h)
        p.lArm.dx = CGFloat(-5 * h); p.rArm.dx = CGFloat(5 * h)
        p.lArm.dy = CGFloat(-3 * h); p.rArm.dy = p.lArm.dy
    }
    return p
}

/// Following your finger: the idle walk's crouched scuttle while moving (eyes leading the way);
/// standing still, he looks up at your finger.
/// Swipe fast and the scuttle turns into a sprint (`run` 0...1): leaning into it, legs swinging
/// wide from the hip, arms pumping, bouncing off the ground between strides.
private func followPose(_ t: Double, _ walk: CGFloat, run: CGFloat = 0, phase: Double? = nil) -> Pose {
    var p = Pose()
    let a = Double(min(1, abs(walk))), dir: CGFloat = walk < 0 ? -1 : 1
    let r = Double(min(1, max(0, run)))
    breathe(&p, t)
    if a < 0.05 { blink(&p, t) }
    p.eyeDY = CGFloat(-3 * (1 - a))
    p.eyeDX = 4 * dir * CGFloat(a)
    if r > 0.55 { p.eyes = .focused }
    let low = 7 * a * (1 - 0.45 * r)
    let phase = phase ?? t / 0.24 * 2 * .pi
    p.legHipPivot = true
    p.bodyDY = CGFloat(low + 1.5 * abs(sin(phase)) * a * (1 - r))
    for i in 0..<4 {
        let s = sin(phase + (i % 2 == 0 ? 0 : .pi))
        let walkLift: CGFloat = s > 0.15 && a > 0.2 ? 6 : 0
        p.legLift[i] = CGFloat(low) + walkLift * CGFloat(1 - r) + CGFloat(r * max(0, s) * 8)
        p.legRot[i] = -dir * CGFloat(34 * r * s)              // feet reach forward, kick back
    }
    p.lArm.dy -= CGFloat(2 * a); p.rArm.dy -= CGFloat(2 * a)
    if r > 0 {
        let s = sin(phase)
        p.bodyRot += dir * CGFloat(9 * r)                     // lean into the sprint
        p.bodyDX += dir * CGFloat(3 * r)
        p.gy = CGFloat(-7 * r * abs(sin(phase)))              // airborne between strides
        p.lArm.rot += CGFloat(40 * r * s); p.lArm.dy -= CGFloat(3 * r)
        p.rArm.rot += CGFloat(40 * r * s); p.rArm.dy -= CGFloat(3 * r)
    }
    return p
}

/// How far up the view reaches: zooms out for the flag so the pole fits in the 30 pt bar.
private func viewTop(_ sc: Scene) -> CGFloat {
    guard sc.mood == .done else { return G.viewTop }
    let celebrateTop: CGFloat = -80     // room for the reaching hand and the confetti
    if sc.t <= celebrateDuration { return celebrateTop }
    return CGFloat(lerp(Double(celebrateTop), -38, power2InOut(seg(sc.t - celebrateDuration, 0, 0.35))))
}

// MARK: - Renderer

enum Renderer {
    /// Where the mood's own animation has him standing (his gx) on the full bar.
    static func restingX(_ sc: Scene) -> CGFloat { sc.mood == .idle ? idlePose(sc.t).gx : 0 }

    /// The gx that puts his middle under view x `vx` on the full bar (same layout as `draw`).
    /// He may walk the whole width of the page, keeping his hands just inside its edges.
    static func mascotX(atViewX vx: CGFloat, bounds: CGRect, scene: Scene) -> CGFloat {
        let s0 = bounds.height / G.viewUnits
        let s = bounds.height / (G.ground + 3 - viewTop(scene))
        let x0 = bounds.minX + 8 + 22 * s0 + G.body.midX * (s0 - s)
        let gx = (vx - x0) / s - G.body.midX
        let minX = (bounds.minX + 2 - x0) / s - G.lArm.minX
        let maxX = (bounds.maxX - 2 - x0) / s - G.rArm.maxX
        return min(maxX, max(minX, gx))
    }

    /// Draws the scene into `bounds` of a flipped view.
    static func draw(_ c: CGContext, bounds: CGRect, scene: Scene, compact: Bool, snow: Bool = true) {
        let s0 = bounds.height / G.viewUnits
        let top = viewTop(scene)
        let s = bounds.height / (G.ground + 3 - top)
        let keepCentre = G.body.midX * (s0 - s)     // zooming keeps the mascot centred where it was
        let x0: CGFloat = (compact ? bounds.minX + 2 + 10 * s0 : bounds.minX + 8 + 22 * s0) + keepCentre

        // While he walks after your finger the text stays put, and only fades out while he's
        // actually over it: on the left, beside his spot, the messages keep showing.
        if !compact {
            let tx = bounds.minX + 8 + 22 * s0 + 206 * s0 + 10
            var alpha: CGFloat = 1
            if let play = scene.play, play.kind == .follow, let gx = play.x {
                let right = x0 + (gx + G.rArm.maxX) * s
                alpha = 1 - min(1, max(0, (right - tx + 6) / 24))
            }
            if alpha > 0.01 {
                c.saveGState()
                c.setAlpha(alpha)
                drawText(scene, x: tx, maxX: bounds.maxX - Me.room - (isWinter ? treeRoom : 6), bounds: bounds)
                c.restoreGState()
            }
        }

        c.saveGState()
        c.clip(to: bounds)
        c.translateBy(x: x0, y: bounds.minY - top * s)
        c.scaleBy(x: s, y: s)
        drawStage(c, scene, compact: compact)
        c.restoreGState()

        // Me, coding on the right (Status page only, not the small mascots).
        if !compact { Me.draw(c, bounds: bounds, scene: scene, t: Me.clock()) }

        // The small mascots (tray, page-switcher icon) get a light dusting, not the whole snowbank.
        if snow && isWinter { drawSnow(c, bounds: bounds, t: CACurrentMediaTime(), light: compact) }
    }

    // MARK: Snow

    /// White pixel flakes drifting down across the whole bar, and a lumpy snowbank along the bottom
    /// that the mascot's feet sink into. Drawn in view points (the bar is 30 pt tall, 2 px per pt).
    /// Snow and the tree come out every year from 1 December to 19 January.
    /// `defaults write com.touchbarclaude.app winter -bool YES/NO` forces it on or off.
    static var isWinter: Bool {
        if let forced = UserDefaults.standard.object(forKey: "winter") as? Bool { return forced }
        let d = Calendar.current.dateComponents([.month, .day], from: Date())
        return d.month == 12 || (d.month == 1 && (d.day ?? 0) <= 19)
    }

    static let treeRoom: CGFloat = 36           // the tree's corner on the right, kept clear of text
    private static let treeGlyph = [
        "........*........",
        "......*****......",
        ".......***.......",
        "......**.**......",
        "........#........",
        ".......###.......",
        "......#o###......",
        ".......###.......",
        "......####o#.....",
        ".....#o######....",
        "....#####o####...",
        "......#####......",
        ".....o#######....",
        "....#####o####...",
        "...#o#########...",
        "..#######o##o###.",
        ".....#######.....",
        "....##o#######...",
        "...#######o####..",
        "..#o####o######o.",
        ".######o####o###.",
        "#o#########o####o",
        ".......TTT.......",
        ".......TTT.......",
    ]
    private static let treeLight = rgb(0x3E9B4F), treeDark = rgb(0x24703A), trunk = rgb(0x7A4B2E)
    private static let bulbs = [rgb(0xFF5A4E), rgb(0xF2C14E), rgb(0x6FB7E8), rgb(0xE86FA8)]

    /// A little pixel Christmas tree near the right end: twinkling baubles and a glowing star.
    private static func drawTree(_ c: CGContext, bounds: CGRect, t: Double) {
        let px: CGFloat = 1
        let cols = CGFloat(treeGlyph[0].count)
        let x0 = (bounds.maxX - Me.room - treeRoom / 2 - cols * px / 2).rounded()   // just left of me
        let y0 = bounds.maxY - CGFloat(treeGlyph.count) * px - 0.5   // trunk sinks into the snow
        let mid = Int(cols) / 2
        var bulb = 0
        for (r, row) in treeGlyph.enumerated() {
            for (col, ch) in row.enumerated() where ch != "." {
                let rect = CGRect(x: x0 + CGFloat(col) * px, y: y0 + CGFloat(r) * px, width: px, height: px)
                switch ch {
                case "*":
                    let glow = 0.85 + 0.15 * sin(t * 3)
                    c.setFillColor(C.gold.copy(alpha: CGFloat(glow)) ?? C.gold)
                case "T": c.setFillColor(trunk)
                case "o":
                    let i = bulb; bulb += 1
                    let on = sin(t * 2.2 + Double(i) * 1.7) > -0.3      // each bauble blinks on its own beat
                    let colr = bulbs[i % bulbs.count]
                    c.setFillColor(on ? colr : (colr.copy(alpha: 0.35) ?? colr))
                default: c.setFillColor(col > mid ? treeDark : treeLight)  // shade the right side
                }
                c.fill(rect)
            }
        }
    }

    private static func drawSnow(_ c: CGContext, bounds: CGRect, t: Double, light: Bool = false) {
        let px: CGFloat = 1                                  // one snow "pixel": 2 screen pixels
        func snap(_ v: CGFloat) -> CGFloat { (v / px).rounded(.down) * px }
        c.saveGState()
        c.clip(to: bounds)

        // Flakes: each has its own column, speed, size and sway, all fixed by its index.
        let count = max(6, Int(bounds.width / 9))
        for i in 0..<count {
            var rng = LCG(i &* 7919 &+ 17)
            let x0 = CGFloat(rng.next()) * bounds.width
            let speed = 4 + 6 * rng.next()                   // pt per second
            let size: CGFloat = rng.next() < 0.25 ? 2 : 1
            let sway = 1 + 2.5 * rng.next(), freq = 0.6 + 0.9 * rng.next(), ph = rng.next() * 6.3
            let span = Double(bounds.height + 4)
            let y = bounds.minY - 2 + CGFloat(fmod(t * speed + rng.next() * span, span))
            var x = x0 + CGFloat(sin(t * freq + ph)) * CGFloat(sway)
            x = fmod(x + bounds.width, bounds.width) + bounds.minX
            let alpha = size > 1 ? 0.95 : 0.55 + 0.35 * rng.next()
            c.setFillColor(CGColor(gray: 1, alpha: CGFloat(alpha)))
            c.fill(CGRect(x: snap(x), y: snap(y), width: size, height: size))
        }

        if !light { drawTree(c, bounds: bounds, t: t) }   // behind the bank, in front of nothing else

        // Snowbank: a few overlapping waves plus two big drifts, so it's uneven and lopsided.
        let w = bounds.width
        func height(_ x: CGFloat) -> CGFloat {
            let u = Double(x)
            var h = 3.0 + 1.2 * sin(u * 0.043 + 1.3) + 0.8 * sin(u * 0.117 + 0.4) + 0.5 * sin(u * 0.29 + 2.1)
            h += 4.0 * exp(-pow((u - Double(w) + Double(Me.room + treeRoom / 2) + 6) / 40, 2))   // a deep drift round the tree
            h += 2.5 * exp(-pow((u - 10) / 26, 2))                       // a smaller one at the left edge
            h += 1.2 * exp(-pow((u - Double(w) * 0.5) / 60, 2))
            return light ? 1 : max(1, CGFloat(h))
        }
        let col: CGFloat = 2
        var x: CGFloat = 0
        while x < w {
            let h = snap(height(x + col / 2))
            let top = bounds.maxY - h
            c.setFillColor(CGColor(srgbRed: 0.80, green: 0.86, blue: 0.95, alpha: 1))   // bluish shade inside
            c.fill(CGRect(x: bounds.minX + x, y: top + 1, width: col, height: h))
            c.setFillColor(CGColor(gray: 1, alpha: 1))                                 // bright crust on top
            c.fill(CGRect(x: bounds.minX + x, y: top, width: col, height: min(h, 1.5)))
            x += col
        }
        // A little sparkle now and then on the crust.
        let n = Int(w / 40)
        for i in 0..<n {
            var rng = LCG(i &* 131 &+ 3)
            let sx = CGFloat(rng.next()) * w
            let tw = sin(t * (1.5 + rng.next() * 2) + rng.next() * 6.3)
            guard tw > 0.85 else { continue }
            c.setFillColor(CGColor(srgbRed: 0.85, green: 0.95, blue: 1, alpha: CGFloat((tw - 0.85) / 0.15)))
            c.fill(CGRect(x: bounds.minX + snap(sx), y: bounds.maxY - snap(height(sx)) - 1, width: 1, height: 1))
        }
        c.restoreGState()
    }

    private static func drawStage(_ c: CGContext, _ sc: Scene, compact: Bool) {
        let t = sc.t
        if let play = sc.play {
            drawPlay(c, sc, play, compact: compact)
            return
        }
        switch sc.mood {
        case .idle:
            var p = idlePose(t)
            if compact { p.gx = 0 }
            applyTyping(&p, sc)
            drawMascot(c, p)

        case .waiting:
            let p = waitingPose(t)
            drawMascot(c, p)
            drawBubble(c, t)

        case .working:
            let clock = workClock(t)
            if !compact { drawWall(c, clock.hammer) }
            if let w = clock.weld {
                if !compact { drawWeldPost(c, w) }
                drawMascot(c, weldPose(w), prop: drawTorch, bodyProp: { drawWeldMask($0, w) })
                drawWeldArc(c, w)
                if w < 0.15 { drawSparks(c, clock.hammer + w) }   // last strike's sparks finish
            } else {
                drawMascot(c, workingPose(clock.hammer), prop: drawHammer)
                drawSparks(c, clock.hammer)
            }

        case .done:
            drawConfetti(c, t)      // behind the mascot
            if t < celebrateDuration {
                drawStompSprite(c, Int(t / stompFrame) % 8)
            } else {
                let tf = t - celebrateDuration
                var p = flagPose(tf)
                applyTyping(&p, sc)
                drawMascot(c, p, bodyProp: { c in drawFlag(c, tf) })
            }
        }
    }

    // MARK: Mascot

    private static func applyArm(_ c: CGContext, _ a: ArmPose, pivot: CGPoint) {
        c.translateBy(x: a.dx, y: a.dy)
        c.translateBy(x: pivot.x, y: pivot.y)
        c.rotate(by: rad(a.rot))
        c.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private static func applyBody(_ c: CGContext, _ p: Pose) {
        c.translateBy(x: p.bodyDX, y: p.bodyDY)
        c.translateBy(x: G.bodyPivot.x, y: G.bodyPivot.y)
        c.rotate(by: rad(p.bodyRot))
        c.scaleBy(x: p.bodySX, y: p.bodySY)
        c.translateBy(x: -G.bodyPivot.x, y: -G.bodyPivot.y)
    }

    static func drawMascot(_ c: CGContext, _ p: Pose, prop: ((CGContext) -> Void)? = nil,
                           bodyProp: ((CGContext) -> Void)? = nil) {
        c.saveGState()
        c.translateBy(x: p.gx, y: p.gy)

        // Legs pivot at the feet and are clipped at the ground so stretching never pokes through.
        c.saveGState()
        c.clip(to: CGRect(x: -60, y: -80, width: 300, height: 80 + G.ground))
        c.setFillColor(C.clay)
        for i in 0..<4 {
            c.saveGState()
            // Legs close in towards the middle when the body is squeezed (turning round).
            let legCX = G.bodyPivot.x + (G.legX[i] + G.legW / 2 - G.bodyPivot.x) * p.bodySX
            if p.bodySX != 1 {
                c.translateBy(x: legCX, y: 0); c.scaleBy(x: max(p.bodySX, 0.5), y: 1); c.translateBy(x: -legCX, y: 0)
            }
            if p.legHipPivot {
                c.translateBy(x: legCX, y: G.hip + p.bodyDY)
                c.rotate(by: rad(p.legRot[i]))
                let len = G.ground - G.hip - p.legLift[i]
                c.fill(CGRect(x: -G.legW / 2, y: -6, width: G.legW, height: len + 6))
                c.restoreGState()
                continue
            }
            c.translateBy(x: legCX, y: G.ground)
            c.rotate(by: rad(p.legRot[i]))
            c.scaleBy(x: 1, y: p.legSY[i])
            let full = G.ground - G.hip + 6
            if p.legUpperDX != 0 {
                let foot: CGFloat = 9
                c.fill(CGRect(x: -G.legW / 2, y: -foot, width: G.legW, height: foot))
                c.fill(CGRect(x: -G.legW / 2 + p.legUpperDX, y: -full, width: G.legW, height: full - foot + 0.5))
            } else {
                c.fill(CGRect(x: -G.legW / 2, y: -full, width: G.legW, height: full - p.legLift[i]))
            }
            c.restoreGState()
        }
        c.restoreGState()

        c.saveGState()
        applyBody(c, p)
        c.setFillColor(C.clay)
        var arms = [(p.lArm, G.lArm, G.lPivot)]
        if !p.rArmHidden {
            var r = G.rArm; r.size.width += p.rArmReach
            arms.append((p.rArm, r, G.rPivot))
        }
        for (arm, rect, pivot) in arms {
            c.saveGState(); applyArm(c, arm, pivot: pivot); c.fill(rect); c.restoreGState()
        }
        c.fill(G.body)
        drawEyes(c, p)
        bodyProp?(c)
        if let prop {
            c.saveGState(); applyArm(c, p.rArm, pivot: G.rPivot); prop(c); c.restoreGState()
        }
        c.restoreGState()
        c.restoreGState()
    }

    /// While you type: his eyes pop up into big emoji eyes that glance left and right.
    private static func applyTyping(_ p: inout Pose, _ sc: Scene) {
        guard sc.typing > 0 else { return }
        p.eyes = .emoji
        p.eyeGrow = CGFloat(backOut(sc.typing))
        // Glance right, then left, then right...: a quick dart, then hold.
        let k = sc.typingT / 0.85
        let i = Int(k.rounded(.down)), f = k - Double(i)
        let to: Double = i % 2 == 0 ? 1 : -1
        let from: Double = i == 0 ? 0 : -to
        p.look = CGFloat(from + (to - from) * power2InOut(seg(f, 0, 0.22))) * CGFloat(min(1, sc.typing * 1.5))
        p.eyeDX = 0; p.eyeDY = 0
    }

    private static let eyeWhite = rgb(0xFFFFFF)
    private static let pupil = rgb(0x111111)

    /// Apple-style emoji eye: a tall white oval with a big dark pupil, grown from the small square eye.
    private static func drawEmojiEye(_ c: CGContext, ex: CGFloat, _ p: Pose) {
        let g = p.eyeGrow
        let toMiddle = (ex < G.body.midX ? 5 : -5) * g      // closer together, like 👀
        let cx = ex + G.eyeSize / 2 + p.eyeDX + toMiddle, cy = G.eyeY + G.eyeSize / 2 + p.eyeDY + 2.5 * g
        // The old square eye shrinks away underneath as the new one grows.
        if g < 1 {
            let s = G.eyeSize * max(0, 1 - g)
            c.setFillColor(C.eye)
            c.fill(CGRect(x: cx - s / 2, y: cy - s / 2, width: s, height: s))
        }
        let w = G.eyeSize + 17 * g, h = (G.eyeSize + 25 * g) * max(0.08, p.blink)
        guard g > 0.02 else { return }
        let white = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
        c.saveGState()
        c.setAlpha(min(1, g * 2.5))
        c.setFillColor(eyeWhite)
        c.fillEllipse(in: white)
        c.setStrokeColor(C.eye.copy(alpha: 0.55) ?? C.eye)
        c.setLineWidth(1.6)
        c.strokeEllipse(in: white)
        // Pupil: a dark oval sliding to the side it looks at, kept inside the white.
        c.addEllipse(in: white); c.clip()
        let pw = w * 0.56, ph = h * 0.62
        let px = cx + p.look * (w / 2 - pw / 2 - 1.2) - pw / 2
        let py = cy + h * 0.06 - ph / 2
        c.setFillColor(pupil)
        c.fillEllipse(in: CGRect(x: px, y: py, width: pw, height: ph))
        c.restoreGState()
    }

    private static func drawEyes(_ c: CGContext, _ p: Pose) {
        if p.eyes == .emoji {
            for ex in G.eyeX { drawEmojiEye(c, ex: ex, p) }
            return
        }
        c.setFillColor(C.eye)
        c.setStrokeColor(C.eye)
        for ex in G.eyeX {
            let x = ex + p.eyeDX, y = G.eyeY + p.eyeDY
            switch p.eyes {
            case .normal:
                let h = G.eyeSize * p.blink
                c.fill(CGRect(x: x, y: y + (G.eyeSize - h) / 2, width: G.eyeSize, height: h))
            case .focused:
                c.fill(CGRect(x: x, y: y + 3, width: G.eyeSize, height: 6))
            case .happy:
                // Pixel ^ made of 6-unit blocks: a bar with a block under each end.
                // Nudged slightly towards the middle of the face.
                // Centred 22 units either side of the middle of the face.
                let cx = (ex < G.body.midX ? G.body.midX - 24 : G.body.midX + 24) + p.eyeDX
                let topGap: CGFloat = 8.5
                let hy = G.body.minY + topGap + p.eyeDY
                c.fill(CGRect(x: cx - 6, y: hy, width: 12, height: 6))
                c.fill(CGRect(x: cx - 12, y: hy + 6, width: 6, height: 6))
                c.fill(CGRect(x: cx + 6, y: hy + 6, width: 6, height: 6))
            case .closed:
                // Asleep: a thin line low in the eye.
                c.fill(CGRect(x: x - 1, y: y + G.eyeSize - 4, width: G.eyeSize + 2, height: 3))
            case .dizzy:
                // Pixel X: corners and middle of a 3x3 grid.
                let cs = G.eyeSize / 3
                for (i, j) in [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)] as [(CGFloat, CGFloat)] {
                    c.fill(CGRect(x: x + i * cs, y: y + j * cs, width: cs, height: cs))
                }
            case .angry:
                // Slanted down towards the middle of the face: the outer top corner stays.
                let left = ex < G.body.midX
                c.fill(CGRect(x: x, y: y + 5, width: G.eyeSize, height: G.eyeSize - 5))
                c.fill(CGRect(x: left ? x : x + G.eyeSize / 2, y: y + 1.5, width: G.eyeSize / 2, height: 3.5))
            case .hidden, .emoji:
                break
            }
        }
    }

    // MARK: Play (reactions to taps)

    private static func drawPlay(_ c: CGContext, _ sc: Scene, _ play: Play, compact: Bool) {
        let u = play.t
        var p: Pose
        switch play.kind {
        case .wave: p = wavePose(u)
        case .jump: p = jumpPose(u)
        case .spin: p = spinPose(u)
        case .heart: p = heartPose(u)
        case .giggle: p = gigglePose(u)
        case .dizzy: p = dizzyPose(u)
        case .sleep: p = sleepPose(u)
        case .wake: p = wakePose(u)
        case .follow: p = followPose(u, play.walk, run: play.run, phase: play.phase)
        }
        // Play where he was standing: idle walks him across the bar (its time is held while he plays).
        if compact { p.gx = 0 }
        else if let x = play.x { p.gx = x }
        else { p.gx += restingX(sc) }
        if play.kind == .follow && play.run > 0.2 && !compact {
            drawRunTrail(c, gx: p.gx, dir: play.walk < 0 ? -1 : 1, run: play.run, phase: play.phase)
        }
        drawMascot(c, p)
        if play.kind == .follow && play.run > 0.2 && !compact {
            drawRunBolts(c, p, dir: play.walk < 0 ? -1 : 1, run: play.run, phase: play.phase)
        }

        c.saveGState()
        c.translateBy(x: p.gx, y: 0)
        switch play.kind {
        case .heart: drawHeart(c, u)
        case .giggle: drawHaHa(c, u)
        case .dizzy: drawDizzy(c, u)
        case .sleep: drawZzz(c, u)
        case .wake: drawStartle(c, u)
        default: break
        }
        c.restoreGState()
    }

    /// Sprinting: speed lines streaming off his back and dust kicked up behind his heels.
    private static func drawRunTrail(_ c: CGContext, gx: CGFloat, dir: CGFloat, run: CGFloat, phase: Double) {
        let k = min(1, (run - 0.2) / 0.5)
        let back = dir > 0 ? gx + G.body.minX - 6 : gx + G.body.maxX + 6   // just behind him
        c.saveGState()
        // Speed lines: three dashes that flicker in length with the stride.
        c.setFillColor(C.pole.copy(alpha: 0.55 * k) ?? C.pole)
        for (n, y) in [CGFloat(8), 26, 44].enumerated() {
            let len = (22 + 14 * CGFloat(abs(sin(phase + Double(n) * 1.3)))) * k
            let x0 = back - dir * (4 + CGFloat(n % 2) * 8)
            c.fill(CGRect(x: dir > 0 ? x0 - len : x0, y: y, width: len, height: 4))
        }
        // Dust: a puff per step, drifting back, rising and shrinking as it fades.
        for n in 0..<3 {
            let f = fmod(phase / .pi + Double(n) / 3, 1)
            let size = CGFloat(10 * (1 - f)) * k
            guard size > 0.5 else { continue }
            c.setFillColor(C.brick.copy(alpha: 0.8 * (1 - f) * k) ?? C.brick)
            let x = back - dir * CGFloat(6 + 34 * f)
            c.fill(CGRect(x: x - size / 2, y: G.ground - size - CGFloat(10 * f), width: size, height: size))
        }
        c.restoreGState()
    }

    private static let boltGlyphs = [
        ["..#", ".#.", "###", ".#.", "#.."],
        ["..#", ".##", "##.", ".#.", "#.."],
    ]

    /// Sprinting: tiny lightning bolts crackle off a foot as it pushes off the ground —
    /// small, brief and not on every step, so they stay subtle.
    private static func drawRunBolts(_ c: CGContext, _ p: Pose, dir: CGFloat, run: CGFloat, phase: Double) {
        let k = min(1, (run - 0.2) / 0.3)
        let step = Int((phase / .pi).rounded(.down))          // one push-off per half stride
        let within = fmod(phase / .pi, 1)
        guard within < 0.8 else { return }                    // shows for most of the step
        var rng = LCG(step &* 31 &+ 5)
        let fade = CGFloat(1 - power3In(within / 0.8)) * k
        // The bar is ~0.27 pt per unit, so a glyph pixel must be ~6 units to read as a bolt (~1.6 pt).
        let px: CGFloat = 6
        let back = dir > 0 ? G.body.minX : G.body.maxX         // just behind his trailing edge
        c.saveGState()
        c.translateBy(x: p.gx, y: p.gy)
        for n in 0..<(rng.next() < 0.5 ? 1 : 2) {
            var glyph = boltGlyphs[Int(rng.next() * 2) % 2]
            if dir < 0 { glyph = glyph.map { String($0.reversed()) } }   // lean away from the run
            let color = rng.next() < 0.5 ? arcBlue : C.gold
            let drift = CGFloat(10 * within)                                 // left behind as he runs
            let cx = back - dir * (CGFloat(8 + 16 * n) + CGFloat(6 * rng.next()) + drift)
            let x = cx - 1.5 * px
            let y = G.ground - 5 * px - CGFloat(n) * 10 - CGFloat(8 * within)
            c.setFillColor(color.copy(alpha: 0.35 * fade) ?? color)        // soft halo
            fillGlyph(c, glyph, x: x - 1.5, y: y - 1.5, px: px + 1)
            c.setFillColor(color.copy(alpha: fade) ?? color)
            fillGlyph(c, glyph, x: x, y: y, px: px)
        }
        c.restoreGState()
    }

    private static func fillGlyph(_ c: CGContext, _ rows: [String], x: CGFloat, y: CGFloat, px: CGFloat) {
        var rects: [CGRect] = []
        for (r, row) in rows.enumerated() {
            for (col, ch) in row.enumerated() where ch == "#" {
                rects.append(CGRect(x: x + CGFloat(col) * px, y: y + CGFloat(r) * px, width: px, height: px))
            }
        }
        c.beginPath(); c.addRects(rects); c.fillPath()
    }

    private static let heartGlyph = [
        ".##.##.",
        "#######",
        "#######",
        ".#####.",
        "..###..",
        "...#...",
    ]
    /// A pink pixel heart pops out beside his head, floats up and fades.
    private static func drawHeart(_ c: CGContext, _ u: Double) {
        guard u >= 0.1 else { return }
        let v = u - 0.1
        let pop = power2Out(seg(v, 0, 0.2))
        let px = 2 * CGFloat(pop)
        let rise = CGFloat(9 * power2Out(seg(v, 0, 1.5)))
        let cx: CGFloat = 114, cy: CGFloat = 6 - rise
        c.saveGState()
        c.setAlpha(CGFloat(0.75 * (1 - seg(v, 1.1, 1.55))))
        c.setFillColor(C.confetti[4])
        fillGlyph(c, heartGlyph, x: cx - 3.5 * px, y: cy - 3 * px, px: px)
        c.restoreGState()
    }

    private static let hGlyph = ["#.#", "#.#", "###", "#.#", "#.#"]
    private static let aGlyph = [".#.", "#.#", "###", "#.#", "#.#"]
    /// "HA" "HA" popping up in turn while he giggles.
    private static func drawHaHa(_ c: CGContext, _ u: Double) {
        guard u < 1.25 else { return }
        let px: CGFloat = 1.8
        let spots: [(CGFloat, CGFloat)] = [(102, -2), (116, -14)]
        let beat = Int(u / 0.3)
        let (x, y) = spots[beat % 2]
        let hop: CGFloat = 0
        c.setFillColor(C.gold.copy(alpha: 0.65) ?? C.gold)
        fillGlyph(c, hGlyph, x: x, y: y + hop, px: px)
        fillGlyph(c, aGlyph, x: x + 4 * px, y: y + hop, px: px)
    }

    private static let starGlyph = [".#.", "###", ".#."]
    private static let angerGlyph = [
        "##.##",
        "#...#",
        ".....",
        "#...#",
        "##.##",
    ]
    /// Stars circling his head while dizzy; a throbbing anger mark while grumpy.
    private static func drawDizzy(_ c: CGContext, _ u: Double) {
        if u < dizzyFor {
            let fade = seg(u, 0, 0.15) * (1 - seg(u, dizzyFor - 0.2, dizzyFor))
            c.saveGState()
            c.setAlpha(CGFloat(0.6 * fade))
            c.setFillColor(C.gold)
            let px: CGFloat = 2
            for i in 0..<2 {
                let a = u * 2 * .pi * 1.0 + Double(i) * .pi
                let x = G.body.midX + CGFloat(26 * cos(a)) - 1.5 * px
                let y = -9 + CGFloat(5 * sin(a)) - 1.5 * px
                fillGlyph(c, starGlyph, x: x, y: y, px: px)
            }
            c.restoreGState()
            return
        }
        let v = u - dizzyFor
        let px = 1.6 * CGFloat(power2Out(seg(v, 0, 0.12)))
        c.setFillColor(rgb(0xE0533D).copy(alpha: 0.6) ?? rgb(0xE0533D))
        fillGlyph(c, angerGlyph, x: 100 - 2.5 * px, y: -4 - 2.5 * px, px: px)
    }

    private static let zGlyph = ["####", "..#.", ".#..", "####"]
    /// "z z z" drifting up and away while he naps.
    private static func drawZzz(_ c: CGContext, _ u: Double) {
        guard u > 1.0 else { return }
        let period = 2.4
        c.saveGState()
        c.setFillColor(C.paper)
        for i in 0..<3 {
            let a = u - 1.0 - Double(i) * period / 3
            guard a >= 0 else { continue }
            let age = fmod(a, period)
            let k = age / period
            c.setAlpha(CGFloat(0.5 * seg(age, 0, 0.3) * (1 - seg(age, 1.7, period))))
            let px = CGFloat(1.2 + 0.8 * k)
            fillGlyph(c, zGlyph, x: 96 + CGFloat(28 * k), y: 6 - CGFloat(26 * k), px: px)
        }
        c.restoreGState()
    }

    private static let bangGlyph = ["#", "#", "#", ".", "#"]
    /// A startled "!" as he wakes.
    private static func drawStartle(_ c: CGContext, _ u: Double) {
        guard u >= 0.12 && u < 0.75 else { return }
        let px: CGFloat = 2
        let hop: CGFloat = 0
        c.setFillColor(C.gold.copy(alpha: 0.65) ?? C.gold)
        fillGlyph(c, bangGlyph, x: 108, y: -6 + hop, px: px)
    }

    // MARK: Props (drawn in right-arm space; hand is around x 98...116, y 26...42)

    private static func drawHammer(_ c: CGContext) {
        // Drawn for the long (reaching) arm: the hand end is at x 107...118.
        c.setFillColor(C.wood)
        c.fill(CGRect(x: 110, y: 4, width: 5, height: 30))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 101, y: -4, width: 23, height: 11))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: 119, y: -4, width: 5, height: 11))
        // The whole arm is drawn again on top, from inside the body to the hand, so it stays
        // joined to the body however far it swings (no gap at the shoulder).
        c.setFillColor(C.clay)
        c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + 11, height: G.rArm.height))
    }

    /// Drawn in body space: raised hand on the body's top-right corner, a vertical pole, and
    /// the flag as 5-unit checker cells (white and grey, since the Touch Bar is black).
    private static func drawFlag(_ c: CGContext, _ tf: Double) {
        let k = flagKey(tf)
        let g: CGFloat = 6.5                     // big flag cells, fewer of them
        // Hand sticks out of the body's right side at arm height, gripping the pole.
        let handTop: CGFloat = G.rArm.minY
        let hx = G.rArm.minX + k.hand
        c.setFillColor(C.clay)
        c.fill(CGRect(x: hx, y: handTop, width: G.rArm.width, height: G.rArm.height))

        // When the flag whips up-left, the top of the pole kicks one cell out to the right of
        // the part in the hand, leaving a step in the pole (as in the reference).
        let poleX = hx + 15
        let topShift: CGFloat = k.shape == .leftHigh ? g : 0
        let poleTopY: CGFloat = handTop - 7 * g
        for (col, row) in flagCells(k.shape) {
            c.setFillColor((row + col) % 2 == 0 ? C.paper : C.flagDark)
            c.fill(CGRect(x: poleX + topShift + CGFloat(col) * g, y: poleTopY + CGFloat(row) * g,
                          width: g, height: g))
        }
        c.setFillColor(rgb(0xFFFFFF))   // white pole
        var y = poleTopY
        while y < handTop {
            let lower = y >= handTop - 3 * g
            c.fill(CGRect(x: lower ? poleX : poleX + topShift, y: y, width: g, height: g + 0.3))
            y += g
        }
    }

    // MARK: World effects

    // MARK: Welding

    private static let maskFront = rgb(0x5A5F66)
    private static let maskBack = rgb(0x3C4046)
    private static let lens = rgb(0x1E3B2C)
    private static let lensLit = rgb(0x4FA872)
    private static let arcBlue = rgb(0xBFE3FF)
    private static let beadCool = rgb(0x8E949B)

    /// The torch, drawn for the long arm like the hammer: nozzle tip at arm x 131 (35 from the pivot).
    private static func drawTorch(_ c: CGContext) {
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 112, y: 29.5, width: 15, height: 6))
        c.setFillColor(C.gold)
        c.fill(CGRect(x: 119, y: 29.5, width: 2, height: 6))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: 127, y: 30.5, width: 4, height: 4))
        c.setFillColor(C.clay)
        c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + 11, height: G.rArm.height))
    }

    /// Welding mask, in body space: drops onto his head, flips down over the eyes (a hinge at the
    /// top, foreshortened as it turns), flips back up and lifts away at the end.
    private static func drawWeldMask(_ c: CGContext, _ w: Double) {
        var drop: CGFloat = 0, alpha: CGFloat = 1
        if w < 0.3 { drop = -22 * CGFloat(1 - power2Out(seg(w, 0, 0.3))) }
        if w > 4.95 { let k = seg(w, 4.95, 5.2); drop = -18 * CGFloat(power3In(k)); alpha = CGFloat(1 - k) }
        guard alpha > 0.01 else { return }
        c.saveGState()
        c.setAlpha(alpha)
        let hinge: CGFloat = 1 + drop
        let theta = (1 - maskDown(w)) * 120 * .pi / 180
        let ext = CGFloat(36 * cos(theta))         // + hangs down over the face, - sticks up
        // Headband with the hinge knobs on both sides.
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: G.body.minX, y: hinge - 1, width: G.body.width, height: 4))
        c.fill(CGRect(x: G.body.minX - 4, y: hinge - 2, width: 6, height: 7))
        c.fill(CGRect(x: G.body.maxX - 2, y: hinge - 2, width: 6, height: 7))
        if ext >= 0 {
            c.setFillColor(maskFront)
            c.fill(CGRect(x: 13, y: hinge, width: 81, height: ext))
            if ext > 14 {
                let burning = w > arcOn && w < arcOff
                let lit = burning ? CGFloat(0.4 + 0.6 * LCG(Int(w * 30)).nextValue) : 0
                c.setFillColor(lens)
                c.fill(CGRect(x: 22, y: hinge + ext * 0.3, width: 63, height: ext * 0.3))
                if lit > 0 {                        // the arc glares in the lens
                    c.setFillColor(lensLit.copy(alpha: lit) ?? lensLit)
                    c.fill(CGRect(x: 22, y: hinge + ext * 0.3, width: 63, height: ext * 0.3))
                }
                c.setFillColor(C.paper.copy(alpha: 0.7) ?? C.paper)
                c.fill(CGRect(x: 26, y: hinge + ext * 0.3 + 2, width: 6, height: 3))
            }
        } else {
            c.setFillColor(maskBack)
            c.fill(CGRect(x: 13, y: hinge + ext, width: 81, height: -ext))
        }
        c.restoreGState()
    }

    /// The steel post he welds: dropped in at the start, with the bead climbing up it,
    /// white-hot at the torch and cooling through gold and orange to grey. Fades out at the end.
    private static func drawWeldPost(_ c: CGContext, _ w: Double) {
        let fall = 1 - power2Out(seg(w, 0.05, 0.35))
        let fade = CGFloat(1 - seg(w, 4.95, 5.2))
        guard fade > 0.01 else { return }
        c.saveGState()
        c.setAlpha(fade)
        c.translateBy(x: 0, y: CGFloat(-40 * fall))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: 121, y: 40, width: 12, height: G.ground - 40))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 121, y: 40, width: 3, height: G.ground - 40))
        c.restoreGState()

        guard w > arcOn else { return }
        c.saveGState()
        c.setAlpha(fade)
        let tipY = weldTip(w).y
        var y = seamBottom
        var n = 0
        while y >= tipY {
            let welded = arcOn + Double((seamBottom - y) / (seamBottom - seamTop)) * (arcOff - arcOn)
            let age = w - welded
            let color = age < 0.25 ? C.paper : age < 0.8 ? C.gold : age < 1.8 ? C.clay : beadCool
            c.setFillColor(color)
            c.fill(CGRect(x: seamX - 2 + (n % 2 == 0 ? 0 : 0.5), y: y - 2, width: 4, height: 2.2))
            y -= 2; n += 1
        }
        c.restoreGState()
    }

    /// The arc: a flickering white-blue glare at the nozzle and a steady spray of sparks.
    private static func drawWeldArc(_ c: CGContext, _ w: Double) {
        guard w > arcOn && w < arcOff else { return }
        let tip = weldTip(w)
        let f = CGFloat(0.6 + 0.4 * LCG(Int(w * 30)).nextValue)
        func square(_ size: CGFloat, _ color: CGColor, _ a: CGFloat) {
            c.setFillColor(color.copy(alpha: a) ?? color)
            c.fill(CGRect(x: tip.x - size / 2, y: tip.y - size / 2, width: size, height: size))
        }
        // Glare: a flickering cross of light rays, then the white-hot core.
        let ray = 9 + 9 * f
        c.setFillColor(arcBlue.copy(alpha: 0.85) ?? arcBlue)
        c.fill(CGRect(x: tip.x - ray, y: tip.y - 1, width: ray * 2, height: 2))
        c.fill(CGRect(x: tip.x - 1, y: tip.y - ray, width: 2, height: ray * 2))
        let d = ray * 0.45
        for (sx, sy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
            c.fill(CGRect(x: tip.x + CGFloat(sx) * d - 1, y: tip.y + CGFloat(sy) * d - 1, width: 2, height: 2))
        }
        square(8 + 3 * f, C.paper, 1)
        square(3, arcBlue, 1)
        // Sparks: a few spawned every 50 ms, flying out and falling with gravity.
        let every = 0.05
        let newest = Int(w / every)
        for idx in max(0, newest - 7)...newest {
            let born = Double(idx) * every
            guard born >= arcOn else { continue }
            let age = w - born
            var rng = LCG(idx &* 7 &+ 3)
            for i in 0..<3 {
                let ang = -Double.pi * (0.05 + 0.9 * rng.next())
                let v = 50 + 110 * rng.next()
                let life = 0.2 + 0.2 * rng.next()
                guard age < life else { continue }
                let x = Double(tip.x) + cos(ang) * v * age
                let y = Double(tip.y) + sin(ang) * v * age + 320 * age * age
                c.setFillColor(i == 0 ? C.paper : i == 1 ? C.gold : C.clay)
                let sz: CGFloat = age < life * 0.5 ? 3 : 2
                c.fill(CGRect(x: (x / 1.5).rounded() * 1.5, y: (y / 1.5).rounded() * 1.5, width: sz, height: sz))
            }
        }
    }

    private static func drawWall(_ c: CGContext, _ t: Double) {
        // A brick lands every second hammer strike; the wall resets after 16 bricks.
        let strikes = t < hammerImpact ? 0 : Int((t - hammerImpact) / hammerPeriod) + 1
        let n = (strikes / 2) % 17
        for i in 0..<n {
            let row = i / 4, col = i % 4
            var y = G.ground - CGFloat(row + 1) * 8 + 1
            let x = 135 + CGFloat(col) * 13 + (row % 2 == 1 ? 6 : 0)
            var color = C.brick
            if i == n - 1 {
                let landed = hammerImpact + Double(2 * n - 1) * hammerPeriod
                let k = clamp01((t - landed) / 0.16)
                y -= CGFloat(14 * (1 - k) * (1 - k))
                if t - landed < 0.5 { color = C.brickNew }
            }
            c.setFillColor(color)
            c.fill(CGRect(x: x, y: y, width: 12, height: 7))
        }
    }

    private static func drawSparks(_ c: CGContext, _ t: Double) {
        guard t >= hammerImpact else { return }
        let k = Int((t - hammerImpact) / hammerPeriod)
        let age = t - (hammerImpact + Double(k) * hammerPeriod)
        guard age < 0.26 else { return }
        var rng = LCG(k)
        for i in 0..<6 {
            let ang = -Double.pi * (0.15 + 0.7 * rng.next())
            let v = 90 + 80 * rng.next()
            let x = 133 + cos(ang) * v * age
            let y = 52 + sin(ang) * v * age + 260 * age * age
            c.setFillColor(i % 2 == 0 ? C.gold : C.paper)
            let sz: CGFloat = age < 0.15 ? 4 : 3
            c.fill(CGRect(x: (x / 2).rounded() * 2, y: (y / 2).rounded() * 2, width: sz, height: sz))
        }
    }

    // MARK: Celebration (sprite frames measured from the reference clip)

    /// One stomp frame. Drawn on the reference's pixel grid: P = one leg width, x in pixels
    /// from the body's left edge, y in pixels up from the ground. Frames: 0 squat, 1-3 reach
    /// up-right (the tilt is drawn as half-pixel steps, not a rotation), 4 squat, 5-7 mirrored.
    private static func drawStompSprite(_ c: CGContext, _ frame: Int) {
        let P: CGFloat = G.legW
        let mirrored = frame >= 5
        let f = frame >= 4 ? frame - 4 : frame
        func px(_ x: CGFloat) -> CGFloat { mirrored ? 8 - x : x }
        // Pieces are collected and filled as one shape, so touching columns have no seams.
        var rects: [CGRect] = []
        func cell(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
            let a = px(x0), b = px(x1)
            rects.append(CGRect(x: G.body.minX + min(a, b) * P, y: G.ground - y1 * P,
                                width: abs(b - a) * P, height: (y1 - y0) * P))
        }
        var eyes: [(CGFloat, CGFloat)] = []
        if f == 0 {
            // Squat: low body, both hands straight out as full squares, stubby legs.
            for lx in [0, 2, 5, 7] as [CGFloat] { cell(lx, 0, lx + 1, 1.5) }
            cell(0, 1, 8, 6.75)
            cell(-2, 1.75, 0, 3.75)
            cell(8, 1.75, 10, 3.75)
            eyes = [(0.9, 3.75), (5.9, 3.75)]
        } else {
            let reachHigh = f == 2
            let lift: CGFloat = f == 3 ? 0.3 : (f == 2 ? 0.3 : 0)   // stomp: far legs leave the ground
            let drop: CGFloat = reachHigh ? -0.25 : 0
            // Legs: near pair planted, far pair (under the raised hand) a little shorter.
            cell(0, 0, 1, 2.6); cell(2, 0, 3, 2.6)
            cell(5, lift, 6, 3.1); cell(7, lift, 8, 3.1)
            // Body columns step up towards the raised hand.
            cell(0, 2.33 + drop, 2, 8.5 + drop)
            cell(2, 2.33 + drop, 4, 9.0 + drop)
            cell(4, 2.8 + drop, 8, 9.5 + drop)
            // Raised hand: a tall block on the top corner; angled further out when reaching high.
            if reachHigh {
                cell(7.5, 8.2, 8, 9.6)
                cell(7.9, 8.25, 9.5, 10.45)
                cell(8, 7.9, 9.0, 8.3)
                cell(8, 7.6, 8.5, 7.95)
            } else {
                cell(7.75, 7.5, 9.75, 10.4)
            }
            // Other hand sticks straight out (lower on the high reach).
            if reachHigh { cell(-2, 2.9, 0, 4.9) } else { cell(-2, 4.25, 0, 6.3) }
            eyes = [(0.9, 6.45 + drop), (6.0, 7.5 + drop)]
        }
        c.setFillColor(C.clay)
        c.beginPath(); c.addRects(rects); c.fillPath()
        rects.removeAll()
        for (ex, ey) in eyes { cell(ex, ey, ex + 1, ey + 1) }
        c.setFillColor(C.eye)
        c.beginPath(); c.addRects(rects); c.fillPath()
    }

    /// Confetti burst sprite, transcribed from the reference's 8 frames. Each frame is a fixed
    /// scatter of 12 px squares (pairs make the bars and diagonals) in a 235 px cell: a tight
    /// cluster that spreads, drifts down and thins out to one dot. The whole cell moves through
    /// the air with the article's particleYOffsets. 0 = orange, 1 = pink, 2 = blue.
    private static let burstY: [CGFloat] = [-65, -72, -76, -70, -58, -42, -22, 0]
    private static let burstFrames: [[(CGFloat, CGFloat, Int)]] = [
        [(43, 39, 0), (55, 39, 0), (103, 44, 1), (91, 56, 1), (18, 72, 2), (18, 84, 2),
         (56, 72, 1), (56, 84, 1), (103, 86, 0), (91, 98, 0), (30, 109, 2), (42, 121, 2),
         (113, 119, 2), (101, 131, 2)],
        [(67, 20, 0), (79, 20, 0), (135, 20, 1), (147, 20, 1), (67, 46, 1), (79, 58, 1),
         (19, 51, 2), (31, 63, 2), (114, 85, 0), (126, 85, 0), (54, 109, 2), (66, 109, 2),
         (149, 121, 2), (161, 133, 2)],
        [(81, 21, 0), (69, 33, 0), (149, 32, 1), (161, 44, 1), (69, 65, 1), (81, 65, 1),
         (12, 78, 2), (24, 78, 2), (116, 86, 0), (128, 98, 0), (55, 109, 2), (43, 121, 2),
         (163, 127, 2), (163, 139, 2)],
        [(73, 26, 0), (73, 38, 0), (204, 34, 1), (204, 46, 1), (67, 66, 1), (55, 78, 1),
         (17, 92, 2), (140, 92, 0), (152, 92, 0), (37, 119, 2), (37, 131, 2),
         (198, 136, 2), (186, 148, 2)],
        [(70, 56, 0), (82, 68, 0), (204, 88, 1), (70, 109, 1), (17, 120, 2), (157, 127, 0),
         (32, 154, 2), (198, 172, 2), (186, 184, 2)],
        [(59, 99, 0), (189, 127, 1), (17, 193, 2), (177, 222, 2)],
        [(17, 149, 0), (147, 176, 1)],
        [(17, 203, 1)],
    ]
    private static let confettiColors: [CGColor] = [rgb(0xD97757), rgb(0xC46686), rgb(0x6A9BCC)]

    private static func drawConfetti(_ c: CGContext, _ t: Double) {
        // Burst 1 fires one frame in, when the right hand is up; burst 2 (mirrored, from the
        // left) fires six frames in, at the opposite stomp. Each repeats every 8 frames.
        let cycle = 8 * stompFrame
        let k: CGFloat = 0.42                      // reference px -> mascot units (square ~ half a leg)
        let cellW = 235 * k
        let sq = 12 * k
        for (delay, mirrored) in [(stompFrame, false), (6 * stompFrame, true)] {
            guard t >= delay else { continue }
            let n = floor((t - delay) / cycle)
            let start = delay + n * cycle
            guard start < celebrateDuration else { continue }
            let frame = Int((t - start) / stompFrame)
            guard frame < 8 else { continue }
            let cellX = mirrored ? G.body.midX + 15 - cellW : G.body.midX - 15
            let cellY: CGFloat = -40 + burstY[frame] * 0.6
            for (x, y, col) in burstFrames[frame] {
                let lx = mirrored ? cellW - x * k - sq : x * k      // scale(-1, 1) for burst 2
                c.setFillColor(confettiColors[col])
                c.fill(CGRect(x: cellX + lx, y: cellY + y * k, width: sq, height: sq))
            }
        }
    }

    /// Pixel "?" in the mascot's orange, synced to the shrug: it pops up and tips over as the
    /// hands go up, wobbles while the shrug is held, and lands with a little bounce.
    private static let questionGlyph = [
        ".###.",
        "#...#",
        "....#",
        "..##.",
        "..#..",
        ".....",
        "..#..",
    ]
    private static func drawBubble(_ c: CGContext, _ t: Double) {
        let u = fmod(t, 1.6)
        var hop = 0.0, tilt = 0.0
        if u < 0.16 { hop = sin(u / 0.16 * .pi / 2) }                                  // pop up
        else if u < 0.55 { hop = 1; tilt = 12 * sin((u - 0.16) / 0.39 * 2 * .pi) }    // wobble
        else if u < 0.7 { hop = 1 - power3In(seg(u, 0.55, 0.7)) * 1.25 }               // drop
        else if u < 0.86 { hop = lerp(-0.25, 0, power2Out(seg(u, 0.7, 0.86))) }       // bounce
        let px: CGFloat = 4
        let w = px * 5, h = px * 7
        let origin = CGPoint(x: 114, y: -12 - CGFloat(hop) * 5)
        c.saveGState()
        c.translateBy(x: origin.x + w / 2, y: origin.y + h)          // tip from the bottom dot
        c.rotate(by: rad(CGFloat(tilt)))
        c.translateBy(x: -w / 2, y: -h)
        c.setFillColor(C.clay)
        var rects: [CGRect] = []
        for (r, row) in questionGlyph.enumerated() {
            for (col, ch) in row.enumerated() where ch == "#" {
                rects.append(CGRect(x: CGFloat(col) * px, y: CGFloat(r) * px, width: px, height: px))
            }
        }
        c.beginPath(); c.addRects(rects); c.fillPath()
        c.restoreGState()
    }

    // MARK: Text

    static var workingTitleWidth: CGFloat = 82

    private static func drawText(_ sc: Scene, x: CGFloat, maxX: CGFloat, bounds: CGRect) {
        let title = NSAttributedString(string: sc.title, attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let sub = NSAttributedString(string: sc.subtitle, attributes: [
            .paragraphStyle: para,
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor(white: 1, alpha: 0.6),
        ])
        let th = title.size().height
        let y = bounds.midY - th / 2
        title.draw(at: NSPoint(x: x, y: y))
        // While working, the subtitle sits after a fixed column (wide enough for the longest
        // spinner verb plus "..."), so it doesn't jump as the words and dots change.
        let titleCol = sc.mood == .working ? workingTitleWidth : title.size().width
        let subX = x + titleCol + 10
        sub.draw(with: NSRect(x: subX, y: y + (th - sub.size().height) / 2 + 0.5, width: max(0, maxX - subX), height: sub.size().height),
                 options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
