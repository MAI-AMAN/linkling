import Foundation

/// Checks the eating motion for many screens, links and starting points.
func runSlurpChecks() {
    func check(_ passed: Bool, _ message: String) {
        if !passed { fputs("FAIL  motion: \(message)\n", stderr); exit(1) }
    }
    func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    check(LinkInput.parse("https://www.example.com/docs")?.display == "example.com/docs", "parse https")
    for bad in ["javascript:alert(1)", "file:///etc/passwd", "https://user:password@example.com", "random words", "https://"] { check(LinkInput.parse(bad) == nil, "reject \(bad)") }
    check(LinkInput.parse("https://example.com/" + String(repeating: "x", count: 120))?.display.count == 35, "limit visible characters")

    for area in [CGSize(width: 1280, height: 730), CGSize(width: 820, height: 1024), CGSize(width: 1728, height: 982)] {
        for cursor: CGPoint? in [nil, .zero, CGPoint(x: area.width, y: area.height), CGPoint(x: area.width / 2, y: area.height / 2)] {
            for left in [true, false] { for length in [60.0, 285] {
                let s = Slurp(length: length, area: area, center: area.width / 2, cursor: cursor, left: left, reduced: false)
                check(gap(s.body(at: 0), s.home) < 0.01 && gap(s.body(at: s.end), s.home) < 0.01, "starts and ends at the notch")
                var body = s.body(at: 0), tail = s.strip(at: 0.3).last!.point, eaten = 0.0
                for step in 1...600 {
                    let t = s.end * Double(step) / 600, p = s.body(at: t), strip = s.strip(at: t)
                    check(gap(p, body) < 45, "he never jumps (\(gap(p, body)) at \(t))")
                    check(p.x >= 32 && p.x <= area.width - 32 && p.y >= 0 && p.y <= area.height - 28, "he stays on screen")
                    check(s.eaten(at: t) >= eaten, "it only goes in")
                    for bit in strip { check(bit.point.x > 0 && bit.point.x < area.width && bit.point.y > 8 && bit.point.y < area.height, "strip stays on screen") }
                    if t > 0.3, let end = strip.last?.point { check(gap(end, tail) < 45, "strip never jumps (\(gap(end, tail)) at \(t))"); tail = end }
                    if t >= s.caught, let near = strip.first?.point { check(abs(gap(near, p) - hypot(Slurp.reach, Slurp.mouthY)) < 0.01, "strip stays in his mouth") }
                    body = p; eaten = s.eaten(at: t)
                }
                check(s.strip(at: s.eatenAt).isEmpty, "all of it is eaten")
                check(s.strip(at: 1).map(\.point) == s.strip(at: 1).map(\.point), "same time, same picture")
            } }
        }
    }
    print("ok    eating motion, 48 flights")
}
