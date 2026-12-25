import CoreGraphics
import Foundation

/// The link's own shape as text: what is written on the strip.
struct LinkInput {
    let canonical: String
    let display: String

    static func parse(_ raw: String) -> LinkInput? {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, input.utf8.count <= 8192,
              input.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              input.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let candidate = input.contains("://") ? input : "https://" + input
        guard let c = URLComponents(string: candidate),
              let scheme = c.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = c.host, host.contains(".") || host == "localhost",
              c.user == nil, c.password == nil, c.url != nil else { return nil }
        let compact = input.replacingOccurrences(of: "https://", with: "", options: .anchored)
            .replacingOccurrences(of: "http://", with: "", options: .anchored)
            .replacingOccurrences(of: "www.", with: "", options: .anchored)
        return LinkInput(canonical: c.string ?? candidate, display: compact.count > 35 ? compact.prefix(27) + "…" + compact.suffix(7) : compact)
    }
}

enum MascotPhase { case idle, approach, slurp, gulp, returning }

struct MascotPose {
    var phase: MascotPhase
    var x = 0.0
    var y = 0.0
    var mouth: Double
    var squash = 0.0
}

enum Motion {
    static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
    static func ease(_ v: Double) -> Double { let u = clamp(v); return u * u * (3 - 2 * u) }
    /// A damped spring going from 0 to 1, `t` seconds after it was let go.
    static func spring(_ t: Double, speed: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let d = speed * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * speed * t) * (cos(d * t) + damping * speed / d * sin(d * t))
    }
}

/// One link eaten like a noodle: it pops out, he chases it, bites the end and slurps it in.
/// Everything is worked out from the time alone, so any moment can be drawn in any order.
/// Coordinates are local to the visible screen, increasing downward.
struct Slurp {
    static let height = 25.0
    /// From the middle of his body to the inside of his mouth.
    static let reach = 15.0
    static let mouthY = 3.5

    let length: Double, reduced: Bool, sign: Double
    let home: CGPoint, source: CGPoint, target: CGPoint
    let area: CGSize
    let caught: Double, eatenAt: Double, gulped: Double, end: Double

    init(length: Double, area: CGSize, center: Double, cursor: CGPoint?, left: Bool, reduced: Bool) {
        self.length = length; self.area = area; self.reduced = reduced
        let dir = left ? -1.0 : 1.0
        sign = dir
        home = CGPoint(x: center, y: 12)
        caught = reduced ? 0.25 : 1.5
        eatenAt = caught + (reduced ? 0.35 : 0.75 + length / 600)
        gulped = eatenAt + (reduced ? 0 : 0.5)
        end = gulped + (reduced ? 0.1 : 0.9)
        let radius = length / 2
        func safe(_ p: CGPoint) -> CGPoint {
            let margin = min(area.width / 2, radius + 64)
            return CGPoint(x: min(area.width - margin, max(margin, p.x)), y: min(area.height - 62, max(75, p.y)))
        }
        if reduced {
            target = safe(CGPoint(x: center, y: 84)); source = target
        } else if let p = cursor {
            source = safe(CGPoint(x: p.x, y: p.y + (p.y > area.height / 2 ? -32 : 32)))
            target = safe(CGPoint(x: source.x + dir * min(area.width * 0.25, 315), y: source.y + (source.y < area.height * 0.52 ? 1 : -1) * min(195, area.height * 0.28)))
        } else {
            source = safe(CGPoint(x: center, y: 84))
            target = safe(CGPoint(x: center + dir * min(355, area.width * 0.28), y: area.height * 0.5))
        }
    }

    // MARK: Eating

    /// Two short tugs, then one long slurp that speeds up to the end.
    private func tugs(_ t: Double) -> (eaten: Double, pull: Double) {
        let u = Motion.clamp((t - caught) / (eatenAt - caught))
        if reduced { return (Motion.ease(u), 0) }
        let a = Motion.clamp(u / 0.2), b = Motion.clamp((u - 0.25) / 0.22), c = Motion.clamp((u - 0.52) / 0.48)
        func pulse(_ v: Double) -> Double { 4 * v * (1 - v) }
        return (0.13 * Motion.ease(a) + 0.2 * Motion.ease(b) + 0.67 * pow(c, 1.9), max(pulse(a), pulse(b), c > 0 && c < 1 ? min(1, c * 5) : 0))
    }
    /// How much of the strip is inside him, in points.
    func eaten(at t: Double) -> Double { length * tugs(t).eaten }

    /// He swells as he eats and settles after the gulp.
    func swell(at t: Double) -> Double {
        guard !reduced else { return 1 }
        return 1 + 0.13 * tugs(t).eaten * (1 - Motion.spring(t - eatenAt - 0.14, speed: 17, damping: 0.5))
    }

    func pose(at t: Double) -> MascotPose {
        if t < caught {
            let u = Motion.ease((t / caught - 0.1) / 0.9)
            // Wide open just before the bite.
            return MascotPose(phase: .approach, mouth: 0.25 + 0.75 * u * u, squash: 0.07 * sin(u * .pi))
        }
        if t < eatenAt {
            let snap = exp(-(t - caught) * 16), pull = tugs(t).pull
            return MascotPose(phase: .slurp, mouth: 0.28 + 0.22 * pull + 0.5 * snap, squash: -0.055 * pull + 0.09 * snap)
        }
        if t < gulped {
            let s = t - eatenAt
            return MascotPose(phase: .gulp, mouth: 0.3 * exp(-s * 22) + 0.13 * abs(sin(s * 13)), squash: 0.17 * exp(-s * 6) * sin(s * 19))
        }
        return MascotPose(phase: .returning, mouth: 0.12, squash: 0.09 * sin(Motion.clamp((t - gulped) / (end - gulped)) * .pi))
    }

    // MARK: Moving

    /// The middle of the free strip while it is running away.
    func middle(at t: Double) -> CGPoint {
        if reduced { return target }
        let v = Motion.ease((t / caught - 0.14) / 0.86)
        return CGPoint(x: source.x + (target.x - source.x) * v,
                       y: max(44, min(area.height - 44, source.y + (target.y - source.y) * v + 40 * sin(2 * .pi * v))))
    }

    private func standing(at t: Double) -> CGPoint {
        // Each tug also pulls him a little way along the strip.
        let lean = 0.3 * eaten(at: t)
        return CGPoint(x: target.x + sign * (lean - length / 2 - Self.reach), y: target.y - Self.mouthY)
    }

    func body(at t: Double) -> CGPoint {
        if reduced { return home }
        if t < caught {
            let u = t / caught, launch = Motion.ease((u - 0.06) / 0.56)
            let prey = middle(at: t - 0.2 * (1 - Motion.ease(u)))
            var p = CGPoint(x: prey.x - sign * (length / 2 + Self.reach), y: prey.y - Self.mouthY)
            p.x -= sign * min(55, abs(p.x - home.x) * 0.15) * sin(.pi * u)
            p.x = max(44, min(area.width - 44, p.x))
            p.y = min(area.height - 42, p.y + 38 * sin(.pi * launch))
            return CGPoint(x: home.x + (p.x - home.x) * launch, y: home.y + (p.y - home.y) * launch)
        }
        if t < gulped { return standing(at: t) }
        let v = Motion.ease((t - gulped) / (end - gulped)), from = standing(at: gulped)
        return CGPoint(x: max(40, min(area.width - 40, from.x + (home.x - from.x) * v + sign * 56 * sin(.pi * v))),
                       y: from.y + (home.y - from.y) * v + 15 * sin(.pi * v))
    }

    // MARK: The strip

    struct Bit { var point: CGPoint; var angle: Double; var half: Double }

    /// The visible strip, one entry per point of length, starting at the end nearest his mouth.
    /// It is bent by turning, never by stretching, so the letters keep their spacing.
    func strip(at t: Double) -> [Bit] {
        let left = length - eaten(at: t)
        guard left > 1.5 else { return [] }
        // Sucked onto his mouth just before the bite.
        let held = reduced ? 0 : Motion.ease((t - caught + 0.24) / 0.24)
        let pull = tugs(t).pull
        let before = middle(at: t - 0.03), now = middle(at: t)
        let climb = atan2(now.y - before.y, max(3, abs(now.x - before.x))) * 0.3 * (1 - held)
        let loose = 1 - Motion.clamp(left / 150)
        let free = reduced ? 0 : 0.34 * Motion.ease(t / 0.5) * (1 - held)
        let whip = reduced ? 0 : held * (0.15 * (1 - 0.7 * pull) + 0.62 * loose * loose)
        let grow = reduced ? 1 : Motion.spring(t, speed: 17, damping: 0.62)

        var bits: [Bit] = []
        var p = CGPoint.zero
        let count = Int(left)
        for i in 0...count {
            let d = Double(i)
            let wave = sin(d * 2 * .pi / 145 + t * 10.5)
            let angle = climb + wave * (free * (0.35 + 0.65 * (1 - d / left)) + whip * min(1, max(0, d - 14) / 60))
            let tail = left - d
            func cap(_ v: Double) -> Double { let r = Self.height / 2; return v >= r ? 1 : max(0, 1 - pow(1 - v / r, 2)).squareRoot() }
            // Pinched by his lips, round where it is free.
            let lips = 0.36 + 0.64 * Motion.ease((d - 12) / 32)
            let near = cap(d) * (1 - held) + lips * held
            bits.append(Bit(point: p, angle: angle, half: Self.height / 2 * min(near, cap(tail)) * grow))
            p.x += cos(angle) * grow; p.y += sin(angle) * grow
        }
        let half = bits[bits.count / 2].point
        let body = body(at: t)
        let mouth = CGPoint(x: body.x + sign * Self.reach, y: body.y + Self.mouthY)
        let start = CGPoint(x: (now.x - sign * half.x) * (1 - held) + mouth.x * held, y: (now.y - half.y) * (1 - held) + mouth.y * held)
        return bits.map { Bit(point: CGPoint(x: start.x + sign * $0.point.x, y: start.y + $0.point.y), angle: sign * $0.angle, half: $0.half) }
    }
}
