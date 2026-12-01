import Cocoa

/// The author, in pixels, on the right end of the Status page: black messy hair, black hoodie,
/// white sneakers and a brown backpack. He sits on a chair, pulls a laptop out of the backpack,
/// opens it and codes. He types along when you type (the same key timing the emoji eyes use),
/// and now and then on his own so he never looks frozen.
/// Drawn in view points like the tree and the snow: one pixel = 1 pt = 2 screen pixels.
enum Me {
    /// Room kept on the right of the Status page for him and his chair.
    static let room: CGFloat = 34
    /// Where his time comes from (swappable to render screenshots frame by frame).
    static var clock: () -> Double = { CACurrentMediaTime() }

    private static func rgb(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }

    // Lifted a little from true black so he shows up on the black Touch Bar.
    private static let palette: [Character: CGColor] = [
        "H": rgb(0x2E2523), "h": rgb(0x5C4943),            // hair, highlight
        "S": rgb(0xF0B07C), "s": rgb(0xD08C5C),            // skin, shadow
        "E": rgb(0x0E0E0E), "y": rgb(0x17110F),            // eyes, brows
        "m": rgb(0x8A4A3A),                                // mouth
        "R": rgb(0xE39A68),                                // ear
        "B": rgb(0x3B3B42), "b": rgb(0x2A2A30),            // hoodie, shadow
        "w": rgb(0xEDEDED),                                // hoodie strings
        "P": rgb(0x2C2C33), "p": rgb(0x222228),            // trousers
        "W": rgb(0xF4F4F4), "g": rgb(0xB9B9B9),            // sneakers, soles
        "K": rgb(0x9A6438), "k": rgb(0x6A4122),            // backpack
        "C": rgb(0x7A7F89), "c": rgb(0x50545C),            // chair
    ]
    private static let laptop = rgb(0xC9CDD3), laptopDark = rgb(0x8C9098)
    private static let glow = rgb(0x9FD3FF)
    private static let sleeve = rgb(0x44444C), sleeveFar = rgb(0x2F2F36)
    private static let hand = rgb(0xF0B07C), handFar = rgb(0xD08C5C)
    private static let bits = [rgb(0x7BD88F), rgb(0xF2C14E), rgb(0x6FB7E8), rgb(0xD97757), rgb(0xC792EA)]

    // 28 x 30, facing left. Arms and the laptop are drawn on top, since they move.
    private static let chair = [
        "............................",
        "............................",
        "............................",
        "............................",
        "............................",
        "............................",
        "............................",
        "............................",
        "............................",
        ".....................CC.....",
        ".....................CC.....",
        ".....................CCKKk..",
        ".....................CKKKKk.",
        ".....................KKkKKk.",
        ".....................KKKKKk.",
        ".....................KKkkKk.",
        ".....................KKKKKk.",
        ".....................KKKKKk.",
        ".....................CKKKk..",
        ".....................CC.....",
        ".........CCCCCCCCCCCCCC.....",
        ".........cccccccccccccc.....",
        "..........c..........c......",
        "..........c..........c......",
        "..........c..........c......",
        "..........c..........c......",
        "..........c..........c......",
        "..........c..........c......",
        ".........cc.........cc......",
        "............................",
    ]
    private static let body = [
        "..........H.HH.H.H..........",
        ".........HHHHHHHHHHH........",
        "........HHHHhHHHHhHHH.......",
        "........HHhHHHHHHHHHH.......",
        "........HHHSHHSHHHHHH.......",
        "........HSSSSSSSSHHHH.......",
        "........HyySSyySSHRHH.......",
        "........SEESSEESSSRSH.......",
        "........SEESSEESSSRSH.......",
        "........SSSSSSSSSSSH........",
        ".........SSSmSSSSSS.........",
        "..........sssssssbbBB.......",
        "...........BwBwBBBBBBB......",
        "...........BwBwBBBBBBb......",
        "...........BBBBBBBBBBb......",
        "...........BBBBBBBBBBb......",
        "...........BBBBBBBBBBb......",
        "....PPPPPPPPPPPPPPPPPb......",
        "....PPPPPPPPPPPPPPPPPp......",
        "....pPPpppppppppppppp.......",
        "....PPPP....................",
        "....PPPP....................",
        "....PPPP....................",
        "....PPPP....................",
        "....PPPP....................",
        "....PPPp....................",
        "..WWWWWW....................",
        ".WWWWWWW....................",
        ".ggggggg....................",
        "............................",
    ]

    /// When he showed up: the laptop comes out of the backpack, then stays out. After the bar has
    /// been away (nothing drawn for a few seconds) he packs up, and takes it out again next time.
    private static var start: Double?
    private static var lastDraw = -100.0

    static func draw(_ c: CGContext, bounds: CGRect, scene: Scene, t: Double) {
        if start == nil || t - lastDraw > 3 { start = t }
        lastDraw = t
        let u = t - (start ?? t)
        let ox = (bounds.maxX - room + 3).rounded(), oy = bounds.maxY - 30
        func px(_ x: CGFloat, _ y: CGFloat, _ col: CGColor, w: CGFloat = 1, h: CGFloat = 1) {
            c.setFillColor(col)
            c.fill(CGRect(x: ox + x, y: oy + y, width: w, height: h))
        }
        func glyph(_ rows: [String], dy: CGFloat = 0, headRows: Int = 0) {
            for (r, row) in rows.enumerated() {
                let shift: CGFloat = r < headRows ? dy : 0
                for (col, ch) in row.enumerated() where ch != "." {
                    guard let colr = palette[ch] else { continue }
                    px(CGFloat(col), CGFloat(r) + shift, colr)
                }
            }
        }
        func limb(from a: CGPoint, to b: CGPoint, _ col: CGColor, _ handCol: CGColor) {
            let n = max(1, Int(max(abs(b.x - a.x), abs(b.y - a.y))))
            for i in 0...n {
                let k = CGFloat(i) / CGFloat(n)
                px((a.x + (b.x - a.x) * k).rounded(), (a.y + (b.y - a.y) * k).rounded(), col, w: 2, h: 2)
            }
            px(b.x.rounded() - 1, b.y.rounded(), handCol, w: 2, h: 2)
        }
        func ease(_ v: Double) -> CGFloat { let x = max(0, min(1, v)); return CGFloat(x * x * (3 - 2 * x)) }

        // Typing: when you type, or in little bursts of his own (a few seconds apart).
        let burst = fmod(u, 6.5)
        let typing = scene.typing > 0.05 || (burst > 3.8 && burst < 5.6)
        let fast = scene.typing > 0.05
        let rate = fast ? 11.0 : 6.0
        let beat = Int(u * rate)

        // The laptop coming out: reach back (0-0.7s), carry it to the lap (0.7-1.4s), open (1.4-1.9s).
        let reach = ease(u / 0.7)
        let carry = ease((u - 0.7) / 0.7)
        let open = ease((u - 1.4) / 0.5)
        let settled = u >= 1.9

        // Head bobs gently while he types.
        let bob: CGFloat = settled && typing && (beat / 3) % 2 == 0 ? 1 : 0

        glyph(chair)
        // Far arm, behind him: on the keyboard once the laptop is out.
        let shoulder = CGPoint(x: 15, y: 12)
        if u >= 1.4 {
            let up: CGFloat = settled && typing && beat % 2 == 1 ? -1 : 0
            limb(from: CGPoint(x: 13, y: 13), to: CGPoint(x: 6, y: 14 + up), sleeveFar, handFar)
        }
        glyph(body, dy: bob, headRows: 11)

        // Blink every few seconds (paint the eyes over with skin).
        if fmod(u, 3.7) < 0.13 {
            px(9, 7 + bob, palette["S"]!, w: 2, h: 2); px(13, 7 + bob, palette["S"]!, w: 2, h: 2)
            px(9, 8 + bob, palette["E"]!, w: 2); px(13, 8 + bob, palette["E"]!, w: 2)
        } else if settled {
            // Eyes follow the screen: a little white glint.
            px(9, 7 + bob, rgb(0xFFFFFF, 0.85))
            px(13, 7 + bob, rgb(0xFFFFFF, 0.85))
        }

        // The laptop.
        let lapY: CGFloat = 16
        if u < 0.7 {
            // still in the backpack: a corner pokes out of the top
            px(23, 10, laptop, w: 3); px(23, 11, laptopDark, w: 3)
        } else if u < 1.4 {
            // carried from the backpack (closed) to his lap
            let from = CGPoint(x: 20, y: 9), to = CGPoint(x: 2, y: lapY - 1)
            let x = from.x + (to.x - from.x) * carry, y = from.y + (to.y - from.y) * carry - 1.5 * sin(.pi * carry)
            px(x.rounded(), y.rounded(), laptop, w: 10); px(x.rounded(), y.rounded() + 1, laptopDark, w: 10)
        }
        if u >= 1.4 {
            px(2, lapY, laptopDark, w: 10)                 // base
            px(3, lapY - 1, laptop, w: 8)                  // keys
            // Lid: hinge at the far end, swinging up from lying flat to standing open.
            let ang = Double(open) * 1.75                  // radians from flat
            let len = 10.0
            let tip = CGPoint(x: 2 + CGFloat(len * cos(ang)), y: lapY - 1 - CGFloat(len * sin(ang)))
            let n = Int(len)
            for i in 0...n {
                let k = CGFloat(i) / CGFloat(n)
                let x = (2 + (tip.x - 2) * k).rounded(), y = (lapY - 1 + (tip.y - lapY + 1) * k).rounded()
                px(x, y, laptop)
                if open > 0.6 { px(x + 1, y, glow.copy(alpha: 0.9 * (open - 0.6) / 0.4) ?? glow) }   // the lit screen
            }
            // Screen light on his face.
            if open > 0.6 {
                let a = (fast ? 0.20 : 0.14) * (open - 0.6) / 0.4
                c.setFillColor(glow.copy(alpha: a) ?? glow)
                c.fill(CGRect(x: ox + 8, y: oy + 5 + bob, width: 6, height: 6))
            }
        }

        // Near arm: reaching back, carrying, or typing.
        if u < 0.7 {
            let hnd = CGPoint(x: 15 + 8 * reach, y: 13 - 2 * reach)
            limb(from: shoulder, to: hnd, sleeve, hand)
        } else if u < 1.4 {
            let x = 20 + (11 - 20) * carry, y = 10 + (lapY - 1 - 10) * carry - 1.5 * sin(.pi * carry)
            limb(from: shoulder, to: CGPoint(x: x, y: y), sleeve, hand)
        } else {
            let up: CGFloat = settled && typing && beat % 2 == 0 ? -1 : 0
            limb(from: shoulder, to: CGPoint(x: 10, y: 14 + up), sleeve, hand)
        }

        // Code flying off the screen while he types: little coloured lines drifting up and fading.
        if settled {
            for i in 0..<6 {
                let life = 1.4
                let born = floor((u - Double(i) * 0.23) / life) * life + Double(i) * 0.23
                let k = (u - born) / life
                var seed = UInt64(Int(born * 100) &* 2654435761 &+ i) & 0xFFFF
                seed = (seed &* 1103515245 &+ 12345) & 0x7FFF
                guard typing || k < 0.999, born > 1.9 else { continue }
                let x = CGFloat(seed % 7) - 1
                let y = 7 - CGFloat(k) * 7
                let w = CGFloat(1 + seed % 3)
                let a = CGFloat(sin(.pi * min(1, k))) * (typing ? 1 : 0.4)
                guard a > 0.05 else { continue }
                let col = bits[Int(seed) % bits.count]
                px(x, y.rounded(), col.copy(alpha: a) ?? col, w: w)
            }
        }
    }
}
