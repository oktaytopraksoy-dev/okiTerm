import Foundation

/// An iris pattern (and eyelid look) drawn in place of greg's natural iris.
/// `paint` gets a point in iris units (center 0,0; edge at distance 1) and returns its color.
public struct EyeStyle {
    public let id: String, name: String
    /// Iris radius in eye units; greg's own is 0.51. Above 1.5 the pattern covers the whole eyeball.
    var radius = 0.53
    var sclera = RGB(248, 246, 242)
    /// Color around the lids (eye shadow), nil = plain skin.
    var lids: RGB?
    /// Patterns that turn once when the eye is clicked.
    var spins = false
    let paint: (Double, Double) -> RGB

    public static func named(_ id: String) -> EyeStyle? { all.first { $0.id == id } }

    // MARK: Colors

    private static let black = RGB(10, 8, 10), red = RGB(205, 22, 38), gold = RGB(232, 165, 45)
    private static let olive = RGB(196, 178, 72), white = RGB(240, 240, 238), dark = RGB(38, 38, 44)
    private static let lilac = RGB(178, 164, 212), purple = RGB(140, 122, 185)

    // MARK: Shapes (true = inside)

    private static func disc(_ u: Double, _ v: Double, _ r: Double) -> Bool { u * u + v * v < r * r }
    private static func ring(_ u: Double, _ v: Double, _ r: Double, _ width: Double) -> Bool { abs(hypot(u, v) - r) < width / 2 }
    private static func slit(_ u: Double, _ v: Double) -> Bool { abs(v) < 0.8 && abs(u) < 0.2 * (1 - v * v / 0.64) }
    private static func bar(_ u: Double, _ v: Double) -> Bool { abs(u) < 0.36 && abs(v) < 0.15 }
    private static func cross(_ u: Double, _ v: Double) -> Bool { bar(u, v) || (abs(u) < 0.14 && abs(v) < 0.62) }

    /// Angle from the nearest of `n` evenly spaced arms (first one up), in -π/n...π/n.
    private static func arm(_ u: Double, _ v: Double, _ n: Double, twist: Double = 0) -> Double {
        let step = 2 * Double.pi / n
        let a = atan2(v, u) + .pi / 2 - twist * hypot(u, v)
        return a - (a / step).rounded() * step
    }

    /// `n` commas on a circle of radius `at`: a round head and a tail curving along the circle.
    private static func tomoe(_ u: Double, _ v: Double, n: Double = 3, at: Double = 0.58, size: Double = 0.18, hollow: Bool = false) -> Bool {
        let d = hypot(u, v), a = arm(u, v, n)
        let head = hypot(d * cos(a) - at, d * sin(a))
        if head < size { return !hollow || head > size * 0.5 }
        let length = 0.85
        guard a > 0, a < length else { return false }
        let k = a / length
        return abs(d - (at + size * 0.75 * k + size * 0.2)) < size * 0.75 * (1 - k)
    }

    /// Curved blades: `width` radians wide at the center, a point at `reach`.
    private static func blades(_ u: Double, _ v: Double, _ n: Double, twist: Double, width: Double, reach: Double = 0.95) -> Bool {
        let d = hypot(u, v)
        return d < reach && abs(arm(u, v, n, twist: twist)) < width * (1 - d / reach)
    }

    /// Three crossed ellipses: Sasuke's six-petal star. <1 inside, smallest over the three.
    private static func petals(_ u: Double, _ v: Double) -> Double {
        (0..<3).map { i -> Double in
            let a = Double(i) * .pi / 3
            let p = u * cos(a) + v * sin(a), q = v * cos(a) - u * sin(a)
            return hypot(p / 0.32, q / 0.9)
        }.min()!
    }

    /// Black on red with the dark rim every sharingan has.
    private static func sharingan(_ id: String, _ name: String, sclera: RGB = RGB(248, 246, 242), lids: RGB? = nil,
                                  _ isBlack: @escaping (Double, Double) -> Bool) -> EyeStyle {
        EyeStyle(id: id, name: name, radius: 0.55, sclera: sclera, lids: lids, spins: true) { u, v in
            !disc(u, v, 0.93) || isBlack(u, v) ? black : red
        }
    }

    private static func classic(_ u: Double, _ v: Double) -> Bool {
        disc(u, v, 0.18) || tomoe(u, v, size: 0.2)
    }
    private static func madara(_ u: Double, _ v: Double) -> Bool {
        disc(u, v, 0.17) || tomoe(u, v, at: 0.58, size: 0.23, hollow: true)
    }
    private static func spokes(_ u: Double, _ v: Double, from: Double) -> Bool {
        let d = hypot(u, v), a = arm(u, v, 3)
        return d * cos(a) > from && abs(d * sin(a)) < 0.15
    }

    // MARK: Styles

    public static let all: [EyeStyle] = [
        sharingan("sharingan", "Sharingan", classic),
        sharingan("sharingan-curse", "Curse Mode Sharingan", sclera: dark, lids: RGB(70, 62, 72), classic),
        sharingan("itachi", "Itachi Mangekyō") { u, v in
            !disc(u, v, 0.1) && (disc(u, v, 0.3) || blades(u, v, 3, twist: 1.5, width: 1.15))
        },
        sharingan("kakashi", "Kakashi Mangekyō") { u, v in
            let d = hypot(u, v), a = arm(u, v, 3, twist: 0.9)
            return ring(u, v, 0.3, 0.14) || disc(u, v, 0.1) || (d > 0.3 && a > -0.75 * (d - 0.1) && a < 0.3)
        },
        sharingan("shisui", "Shisui Mangekyō") { u, v in
            !disc(u, v, 0.1) && (disc(u, v, 0.27) || blades(u, v, 4, twist: 1.1, width: 0.95))
        },
        sharingan("sasuke", "Sasuke Mangekyō") { u, v in
            let p = petals(u, v)
            return p > 1 || disc(u, v, 0.17) || ring(u, v, 0.36, 0.05)
        },
        sharingan("sasuke-eternal", "Sasuke Eternal Mangekyō") { u, v in
            if disc(u, v, 0.12) { return false }
            return petals(u, v) > 1 || disc(u, v, 0.26) || blades(u, v, 3, twist: 0, width: 0.75)
        },
        sharingan("izuna", "Izuna Mangekyō") { u, v in
            !disc(u, v, 0.2) && (disc(u, v, 0.42) || spokes(u, v, from: 0.3))
        },
        sharingan("madara", "Madara Mangekyō", madara),
        sharingan("madara-eternal", "Madara Eternal Mangekyō") { u, v in
            madara(u, v) || spokes(-u, -v, from: 0.45)
        },
        EyeStyle(id: "rinnegan", name: "Rinnegan", radius: 2) { u, v in
            let d = hypot(u, v) * 2 // back to eye units: rings run over the whole eyeball
            if d < 0.07 { return black }
            return abs(d / 0.17 - (d / 0.17).rounded()) < 0.13 && d > 0.1 ? RGB(45, 34, 72) : purple
        },
        EyeStyle(id: "byakugan", name: "Byakugan", radius: 0.55) { u, v in
            let d = hypot(u, v)
            return d > 0.94 ? RGB(130, 118, 158) : Greg.lerp(RGB(238, 232, 248), lilac, d)
        },
        EyeStyle(id: "byakugan-active", name: "Byakugan (activated)", radius: 0.55) { u, v in
            let d = hypot(u, v), a = atan2(v, u)
            let line = RGB(128, 112, 165)
            if d > 0.94 || ring(u, v, 0.26, 0.06) { return line }
            if d > 0.5 && d < 0.82 && sin(a * 18) > 0.45 { return line }
            return Greg.lerp(RGB(238, 232, 248), lilac, d)
        },
        EyeStyle(id: "nine-tails", name: "Nine Tails") { u, v in slit(u, v) || !disc(u, v, 0.93) ? black : red },
        EyeStyle(id: "sage", name: "Naruto Sage Mode", lids: RGB(225, 95, 25)) { u, v in
            if bar(u, v) || !disc(u, v, 0.93) { return black }
            let d = hypot(u, v)
            return d > 0.6 && d < 0.85 && sin(atan2(v, u) * 16) > 0.6 ? RGB(150, 95, 20) : gold
        },
        EyeStyle(id: "sage-nine-tails", name: "Sage Nine Tails", lids: RGB(225, 95, 25)) { u, v in
            cross(u, v) || !disc(u, v, 0.93) ? black : red
        },
        EyeStyle(id: "jiraiya", name: "Jiraiya Sage Mode", lids: RGB(150, 20, 32)) { u, v in
            bar(u, v) || !disc(u, v, 0.92) ? black : white
        },
        EyeStyle(id: "gaara", name: "Gaara", lids: RGB(28, 26, 30)) { u, v in
            let d = hypot(u, v)
            return d > 0.92 ? RGB(60, 105, 110) : Greg.lerp(RGB(205, 232, 228), RGB(125, 185, 182), d)
        },
        EyeStyle(id: "shukaku", name: "Shukaku", radius: 0.42, sclera: dark, lids: RGB(28, 26, 30)) { u, v in
            if !disc(u, v, 0.92) { return black }
            let star = pow(abs(u), 0.6) + pow(abs(v), 0.6) < 0.72
            let dots = hypot(abs(u) - 0.42, abs(v) - 0.42) < 0.13
            return star || dots ? black : gold
        },
        EyeStyle(id: "orochimaru", name: "Orochimaru", lids: RGB(120, 70, 150)) { u, v in
            slit(u, v) || !disc(u, v, 0.93) ? black : olive
        },
        EyeStyle(id: "curse", name: "Curse Mode", radius: 0.42, sclera: dark) { u, v in disc(u, v, 0.42) ? black : gold },
        EyeStyle(id: "jugo", name: "Jūgo Curse Mode", sclera: dark, lids: RGB(80, 76, 80)) { _, _ in gold },
        EyeStyle(id: "kidomaru", name: "Kidōmaru Curse Mode", radius: 0.32, sclera: dark, lids: RGB(100, 48, 42)) { u, v in
            disc(u, v, 0.32) ? black : disc(u, v, 0.8) ? gold : white
        },
        EyeStyle(id: "kisame", name: "Kisame", radius: 0.2, lids: RGB(95, 115, 135)) { u, v in
            disc(u, v, 0.65) ? RGB(215, 185, 130) : black
        },
        EyeStyle(id: "kakuzu", name: "Kakuzu", sclera: RGB(118, 42, 66)) { u, v in
            disc(u, v, 0.94) ? RGB(95, 200, 125) : RGB(30, 70, 45)
        },
        EyeStyle(id: "zetsu", name: "Zetsu", lids: RGB(60, 66, 62)) { u, v in
            !disc(u, v, 0.94) || ring(u, v, 0.3, 0.12) ? RGB(60, 50, 16) : olive
        },
    ]
}
