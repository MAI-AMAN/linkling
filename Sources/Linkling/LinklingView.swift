import AppKit
import QuartzCore

private let mint = NSColor(srgbRed: 0.41, green: 0.91, blue: 0.72, alpha: 1)
private let mintDark = NSColor(srgbRed: 0.15, green: 0.57, blue: 0.47, alpha: 1)
private let ink = NSColor(srgbRed: 0.065, green: 0.09, blue: 0.105, alpha: 1)
private let amber = NSColor(srgbRed: 1.0, green: 0.71, blue: 0.35, alpha: 1)
private let panelSize = NSSize(width: 138, height: 49)

private func roundRect(_ r: NSRect, _ radius: CGFloat, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 1) {
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    fill.setFill(); p.fill()
    if let stroke {
        stroke.setStroke()
        p.lineWidth = lineWidth
        p.stroke()
    }
}
private func oval(_ r: NSRect, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 1) {
    let p = NSBezierPath(ovalIn: r)
    fill.setFill(); p.fill()
    if let stroke { stroke.setStroke(); p.lineWidth = lineWidth; p.stroke() }
}
private func drawText(_ s: String, at p: NSPoint, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let size = (s as NSString).size(withAttributes: attrs)
    var point = p
    if alignment == .center { point.x -= size.width / 2 }
    else if alignment == .right { point.x -= size.width }
    (s as NSString).draw(at: point, withAttributes: attrs)
}
private func line(_ a: NSPoint, _ b: NSPoint, color: NSColor, width: CGFloat = 1) {
    let p = NSBezierPath(); p.move(to: a); p.line(to: b)
    p.lineWidth = width; p.lineCapStyle = .round
    color.setStroke(); p.stroke()
}
private func translated(_ offset: NSPoint, rotation: CGFloat = 0, scaleX: CGFloat = 1, scaleY: CGFloat = 1, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let transform = AffineTransform(translationByX: offset.x, byY: offset.y)
    (transform as NSAffineTransform).concat()
    if rotation != 0 {
        (AffineTransform(rotationByRadians: rotation) as NSAffineTransform).concat()
    }
    if scaleX != 1 || scaleY != 1 {
        (AffineTransform(scaleByX: scaleX, byY: scaleY) as NSAffineTransform).concat()
    }
    body()
    NSGraphicsContext.restoreGraphicsState()
}

/// Linkling himself, from version 1.3: he hangs from the notch, chases a link and slurps it up.
/// He only acts. Saving happens in `Library`.
final class LinklingView: NSView {
    override var isFlipped: Bool { true }
    private var timer: Timer?
    private var start = CACurrentMediaTime()
    private var animationStarted: CFTimeInterval = 0
    private var meal: Slurp?
    private var letters: [Letter] = []
    private(set) var words: String? { didSet { wake() } }
    private var isDragTarget = false { didSet { wake() } }
    private var pointer = NSPoint(x: 69, y: 30)
    private(set) var isHovering = false { didSet { if isHovering != oldValue { wake() } } }
    private var tracking: NSTrackingArea?
    /// True while the panel below him is open; he stays alert.
    var isAttentive = false { didSet { wake() } }
    var isEating: Bool { meal != nil }
    var onClick: () -> Void = {}
    var onHide: () -> Void = {}
    var onLinks: ([URL], String) -> Void = { _, _ in }
    var onFinished: () -> Void = {}
    private var homeScreen: NSScreen?
    /// The monitor he is visiting, when the owner calls him from one without his notch.
    private var visiting: NSScreen?
    private var isLeaving = false
    private var room: CGRect = .zero
    private var center: CGFloat = 0
    private var leftNext = false
    private var topX: CGFloat { bounds.midX }
    private var didBiteUntil: Double = 0
    var shortcutName = "" { didSet { updateControls() } }

    // MARK: Staying out of the way

    /// Clicks go through him to whatever is below, unless the owner clearly wants him: the pointer is on him over
    /// the bare desktop, rests on the notch, or carries a link. Over a window he tucks up as the pointer comes near.
    private var isDucking = false
    private var isSummoned = false
    private var clearSince: Double?
    private var restingSince: Double?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var notch: CGRect = .zero
    /// Where the pointer is and whether a button is down. The checks supply their own.
    var pointerNow: () -> (CGPoint, Bool) = { (NSEvent.mouseLocation, NSEvent.pressedMouseButtons != 0) }

    /// Whether a window is open where he hangs. The checks can pretend the desktop is bare.
    var isCovered: (CGRect) -> Bool = LinklingView.windowBelow
    private static func windowBelow(_ rect: CGRect) -> Bool {
        guard let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let flipped = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        return list.contains { info in
            guard info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            return frame.intersects(flipped)
        }
    }

    private func isCarryingLink(_ pressed: Bool) -> Bool {
        let board = NSPasteboard(name: .drag)
        guard pressed else { dragCount = board.changeCount; return false }
        return board.changeCount != dragCount && board.availableType(from: registeredDraggedTypes) != nil
    }

    private func react(_ now: Double) {
        guard let window, meal == nil, frozen == nil else { return }
        let (point, pressed) = pointerNow()
        let carrying = isCarryingLink(pressed)
        let body = window.frame
        let onNotch = notch.contains(point)
        let near = body.insetBy(dx: isAttentive ? 0 : -20, dy: isAttentive ? 0 : -20).contains(point)

        // Resting on the notch calls him; just passing it on the way to a window doesn't.
        // His antenna counts too, but only the tip itself: a window's close button can sit right beside it.
        let onAntenna = !isOut && abs(point.x - body.midX) < 7 && point.y <= body.maxY && point.y > body.maxY - 12
        if onNotch || onAntenna, !pressed { restingSince = restingSince ?? now } else { restingSince = nil }
        if let restingSince, now - restingSince > 0.25 { isSummoned = true }
        if !onNotch, !body.contains(point) { isSummoned = false }

        let covering = near && !onNotch && !isSummoned && !carrying && isCovered(body)
        if covering {
            clearSince = nil
            isDucking = true
        } else if isSummoned || carrying {
            isDucking = false
        } else if isDucking, !near {
            clearSince = clearSince ?? now
            if now - clearSince! > 0.6 { isDucking = false; clearSince = nil }
        }

        let local = CGPoint(x: point.x - body.minX, y: body.maxY - point.y)
        let wanted = isSummoned || (body.contains(point) && !covering && !isDucking && (isOut || onTip(local)))
        let takesClicks = carrying || wanted
        if window.ignoresMouseEvents == takesClicks { window.ignoresMouseEvents = !takesClicks }
        if wanted, !carrying {
            if pointer != local { pointer = local; needsDisplay = true }
            isHovering = isSummoned || isOut || onTip(local)
        } else { isHovering = false }
        if shouldBeOut != isOut { wake() }
    }

    /// While tucked in, only his antenna tip counts.
    private func onTip(_ p: CGPoint) -> Bool { p.y < 26 && abs(p.x - topX) < 18 }

    // MARK: Hiding

    /// His normal state: tucked into the notch with only his antenna out. He comes out while the pointer is on him,
    /// and to eat, speak or ask, then goes back. When false he hangs there all the time.
    var wantsHidden = false { didSet { wake() } }
    private(set) var isOut = false
    private var changedAt = -10.0
    private var shouldBeOut: Bool { meal != nil || isDragTarget || (!isDucking && wantsOut) }
    private var wantsOut: Bool { isAttentive || isDragTarget || words != nil || isHovering || (!wantsHidden && !isLeaving) }

    /// How far he hangs down (0 to 1, a little past 1 as he bounces) and how he swings.
    private func hang(_ now: Double) -> (out: Double, swing: Double) {
        let t = now - changedAt
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return (isOut ? 1 : 0, 0) }
        guard isOut else {
            // A small dip first, then up he goes.
            let u = Motion.clamp(t / 0.34)
            return (1 + 0.1 * sin(min(1, u / 0.35) * .pi) - pow(Motion.clamp((u - 0.25) / 0.75), 2) * 1, 0)
        }
        return (Motion.spring(t, speed: 13, damping: 0.42), t > 3 ? 0 : 0.34 * exp(-2.1 * t) * sin(8.5 * t))
    }

    private func wake() {
        if shouldBeOut != isOut {
            isOut = shouldBeOut
            changedAt = CACurrentMediaTime()
            // He leaves for a meal from wherever he is; the chase draws him itself.
            if meal != nil { changedAt = -10 }
            updateControls()
        }
        startTimer()
        needsDisplay = true
    }

    private static func notchScreen(_ screens: [NSScreen]) -> NSScreen? { screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first }

    /// Moves him to the monitor under `point`. He goes home by himself once he is done there.
    func visit(_ point: CGPoint) {
        guard meal == nil else { return }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return }
        let next = screen == Self.notchScreen(screens) ? nil : screen
        isLeaving = false
        guard next != visiting else { return }
        visiting = next
        isOut = false
        dock()
    }

    /// Up behind the edge of the monitor first, then down from the notch.
    private func goHomeWhenDone(_ now: Double) {
        guard visiting != nil, meal == nil, words == nil, !isAttentive, !isDragTarget else { return }
        if !isLeaving {
            isLeaving = true
            wake()
        } else if now - changedAt > 0.36 {
            visiting = nil
            isLeaving = false
            isHovering = false
            dock()
            wake()
        }
    }

    func locate() {
        let screens = NSScreen.screens
        guard let screen = visiting ?? Self.notchScreen(screens) else { return }
        homeScreen = screen
        let frame = screen.frame
        let safeTop = min(screen.visibleFrame.maxY,frame.maxY-screen.safeAreaInsets.top)
        let mid: CGFloat, reach: CGFloat
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            mid = (l.maxX+r.minX)/2
            reach = (r.minX-l.maxX)/2
        } else { mid = frame.midX; reach = 38 }
        // One point more, because a pointer pushed to the very top sits on the edge.
        let edge = min(safeTop, frame.maxY - 4)
        notch = CGRect(x: mid - reach, y: edge, width: reach * 2, height: frame.maxY + 1 - edge)
        room = CGRect(x:screen.visibleFrame.minX,y:screen.visibleFrame.minY,width:screen.visibleFrame.width,
                      height:safeTop-screen.visibleFrame.minY)
        center = mid-room.minX
    }
    func dock() {
        guard let win = window, meal == nil else { return }
        locate()
        let size = CGSize(width: max(panelSize.width, 2 * (32 + labelWidth)), height: panelSize.height)
        let dest = CGRect(x:room.minX+center-size.width/2,y:room.maxY-size.height,width:size.width,height:size.height)
        win.setFrame(dest,display:false)
        react(CACurrentMediaTime())
        updateControls()
    }
    func resetHome() {
        isDragTarget = false
        isHovering = false
        meal = nil
        words = nil
        visiting = nil
        isLeaving = false
        isSummoned = false
        dock()
        wake()
    }
    private func updateControls() {
        setAccessibilityElement(meal == nil)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Linkling, your link librarian")
        setAccessibilityHelp("Drop a URL, click to type, or summon with \(shortcutName).")
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name: wantsHidden ? "Keep Linkling out" : "Hide Linkling") { [weak self] in self?.onHide(); return true }])
        needsDisplay = true
    }
    override func accessibilityPerformPress() -> Bool {
        guard meal == nil else { return false }
        onClick()
        return true
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        setAccessibilityElement(false)
        registerForDraggedTypes([.URL, .string, NSPasteboard.PasteboardType("public.url")])
        updateControls()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
    deinit { timer?.invalidate() }
    
    private var speed = 0.0
    private func startTimer() {
        let now = CACurrentMediaTime()
        let wanted = meal != nil || now - changedAt < 2.6 ? 60.0 : isOut || isHovering || visiting != nil ? 15 : 8
        guard wanted != speed else { return }
        speed = wanted
        timer?.invalidate()
        timer = nil
        let time = Timer(timeInterval: 1 / wanted, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer = time
        time.tolerance = 0.002
        RunLoop.main.add(time, forMode: .common)
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let meal, now - animationStarted >= meal.end {
            self.meal = nil
            words = "Yum!"
            didBiteUntil = now + 0.8
            dock()
            onFinished()
        }
        if words != nil, meal == nil, now > didBiteUntil { words = nil; dock() }
        goHomeWhenDone(now)
        react(now)
        startTimer()
        // Tucked away and still: he only watches for the pointer, there is nothing to draw.
        if speed > 8 { needsDisplay = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.activeAlways,.inVisibleRect,.mouseMoved,.mouseEnteredAndExited], owner: self)
        tracking = t
        addTrackingArea(t)
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { if !isSummoned { isHovering = false } }
    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        isHovering = isSummoned || isOut || onTip(pointer)
        needsDisplay = true
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        guard meal == nil else { return }
        pointer = convert(event.locationInWindow, from: nil)
        if showsHide && hideRect.contains(pointer) { isSummoned = false; isHovering = false; onHide() } else { onClick() }
    }

    /// Shows a few words beside him for a moment.
    func say(_ text: String) {
        guard meal == nil else { return }
        didBiteUntil = CACurrentMediaTime() + 2.4
        words = text
        dock()
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// Plays the chase. A link he can't draw is still saved, just without the show.
    func bite(_ url: URL, at cursor: CGPoint? = nil) {
        if let cursor { visit(cursor) }
        guard meal == nil, let input = LinkInput.parse(url.absoluteString) else { return }
        locate()
        guard room.width > 0, room.height > 0 else { return }
        let local = cursor.flatMap { p -> CGPoint? in
            guard homeScreen?.frame.contains(p) == true else { return nil }
            return CGPoint(x:p.x-room.minX,y:room.maxY-p.y)
        }
        let left = local.map { $0.x >= room.midX-room.minX } ?? leftNext
        leftNext.toggle()
        isDragTarget = false
        isHovering = false
        words = nil
        letters = Self.letters(input.display)
        let plan = Slurp(length: Self.length(letters), area: room.size, center: center, cursor: local, left: left, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        animationStarted = CACurrentMediaTime()
        meal = plan
        window?.ignoresMouseEvents = true
        let depth = min(room.height, ceil(max(plan.source.y, plan.target.y) + 145))
        window?.setFrame(CGRect(x: room.minX, y: room.maxY - depth, width: room.width, height: depth), display: false)
        updateControls()
        wake()
    }

    private func dragged(_ board: NSPasteboard) -> (urls: [URL], words: String) {
        let urls = (board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []).filter { ["http", "https"].contains($0.scheme?.lowercased()) }
        return urls.isEmpty ? LinkText.parse(board.string(forType: .string) ?? "") : (urls, "")
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard meal == nil, !dragged(sender.draggingPasteboard).urls.isEmpty else { return [] }
        isDragTarget = true
        needsDisplay = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDragTarget && meal == nil ? .copy : []
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragTarget = false
        needsDisplay = true
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { isDragTarget = false; needsDisplay = true }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !dragged(sender.draggingPasteboard).urls.isEmpty }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDragTarget = false
        needsDisplay = true
        let found = dragged(sender.draggingPasteboard)
        guard meal == nil, !found.urls.isEmpty else { return false }
        onLinks(found.urls, found.words)
        return true
    }

    private var label: String? {
        if isDragTarget { return "Drop" }
        if let words { return words }
        guard isHovering else { return nil }
        return isAttentive ? nil : "Link"
    }
    private var showsHide: Bool { isHovering && isOut && words == nil && !isDragTarget }
    private var hideRect: NSRect { NSRect(x: topX - 69, y: 16, width: 42, height: 21) }
    private static let labelFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
    private var labelWidth: CGFloat {
        guard let words else { return 42 }
        return max(42, ceil((words as NSString).size(withAttributes: [.font: Self.labelFont]).width) + 18)
    }
    private func pill(_ text: String, _ rect: NSRect, lit: Bool) {
        roundRect(rect, 10.5, fill: lit ? mint : ink, stroke: mint)
        drawText(text, at: CGPoint(x: rect.midX, y: rect.minY + 3), font: Self.labelFont, color: lit ? ink : mint, alignment: .center)
    }

    /// For pictures in the checks.
    func stage(hovering: Bool = false, dropping: Bool = false, hidden: Bool = false, words: String? = nil, since: Double = 10) {
        wantsHidden = hidden; isHovering = hovering; isDragTarget = dropping; self.words = words
        didBiteUntil = .greatestFiniteMagnitude
        frozen = CACurrentMediaTime()
        changedAt = frozen! - since
    }
    private var frozen: Double?
    @discardableResult
    func stageMeal(_ url: URL, area: CGSize, at time: Double) -> Slurp? {
        guard let input = LinkInput.parse(url.absoluteString) else { return nil }
        letters = Self.letters(input.display)
        meal = Slurp(length: Self.length(letters), area: area, center: area.width / 2, cursor: nil, left: false, reduced: false)
        frozen = time
        return meal
    }

    // MARK: Drawing

    private func drawMascot(pose: MascotPose, now: Double, look: NSPoint, inMouth: (() -> Void)? = nil) {
        let x = CGFloat(pose.x), y = CGFloat(pose.y) + 13
        let mouth = CGFloat(pose.mouth)
        let idle = pose.phase == .idle
        // A soft, asymmetric alien with ears, feet and two eyes; not a wedge-cut disk.
        // It leans into each bite and its rounded jaw opens and shuts separately.
        translated(NSPoint(x: x, y: y), rotation: pose.phase == .returning ? -0.06 : 0, scaleX: 1+CGFloat(pose.squash), scaleY: 1-CGFloat(pose.squash)) {
            // Stubby feet respond to motion. They are separate from the rounded body.
            let step: CGFloat = (idle ? 0 : sin(now * 24) * 2.6)
            roundRect(NSRect(x:-17,y:17+step,width:13,height:9), 4, fill: mintDark)
            roundRect(NSRect(x:3,y:17-step,width:14,height:9), 4, fill: mintDark)
            let body = NSBezierPath()
            body.move(to:NSPoint(x:-22,y:5))
            body.curve(to:NSPoint(x:-15,y:-20), controlPoint1:NSPoint(x:-30,y:-7), controlPoint2:NSPoint(x:-24,y:-17))
            body.curve(to:NSPoint(x:13,y:-21), controlPoint1:NSPoint(x:-7,y:-27), controlPoint2:NSPoint(x:3,y:-25))
            body.curve(to:NSPoint(x:25,y:-5), controlPoint1:NSPoint(x:25,y:-18), controlPoint2:NSPoint(x:24,y:-14))
            body.curve(to:NSPoint(x:22,y:15), controlPoint1:NSPoint(x:28,y:2), controlPoint2:NSPoint(x:27,y:11))
            body.curve(to:NSPoint(x:0,y:23), controlPoint1:NSPoint(x:17,y:23), controlPoint2:NSPoint(x:10,y:24))
            body.curve(to:NSPoint(x:-22,y:5), controlPoint1:NSPoint(x:-14,y:23), controlPoint2:NSPoint(x:-22,y:15))
            body.close()
            NSGradient(colors:[NSColor(srgbRed:0.56,green:0.99,blue:0.80,alpha:1),mint,NSColor(srgbRed:0.19,green:0.65,blue:0.54,alpha:1)])?.draw(in:body, angle:75)
            mint.withAlphaComponent(0.95).setStroke(); body.lineWidth=1.4; body.stroke()
            // Little antenna — a uniquely identifiable silhouette.
            let antenna = NSBezierPath()
            antenna.move(to:NSPoint(x:-10,y:-21)); antenna.curve(to:NSPoint(x:-14,y:-32),controlPoint1:NSPoint(x:-12,y:-27),controlPoint2:NSPoint(x:-8,y:-29))
            mintDark.setStroke(); antenna.lineWidth=3.2; antenna.lineCapStyle = .round; antenna.stroke()
            oval(NSRect(x:-17.5,y:-35.5,width:8,height:8),fill:amber,stroke:ink,lineWidth:0.8)
            // Highlight along the bean-shaped shell.
            let shine = NSBezierPath(); shine.move(to:NSPoint(x:-18,y:-12)); shine.curve(to:NSPoint(x:-1,y:-20),controlPoint1:NSPoint(x:-13,y:-18),controlPoint2:NSPoint(x:-6,y:-21))
            NSColor.white.withAlphaComponent(0.52).setStroke(); shine.lineWidth=2; shine.lineCapStyle = .round; shine.stroke()
            
            let blinkCycle = now.truncatingRemainder(dividingBy: 5.1)
            let blinking = blinkCycle > 4.84 && blinkCycle < 5.02 && idle
            let eyeH: CGFloat = blinking ? 1.5 : 10
            let lx = max(-1.9, min(2.0, (look.x - x) / 32))
            let ly = max(-1.2, min(1.2, (look.y - y) / 42))
            for eyeX in [-9.0, 4.0] {
                oval(NSRect(x:CGFloat(eyeX)-4.6,y:-10,width:9.2,height:eyeH),fill:ink)
                if !blinking {
                    oval(NSRect(x:CGFloat(eyeX)+lx-0.8,y:-8+ly,width:2.6,height:2.6),fill: .white.withAlphaComponent(0.95))
                }
            }
            oval(NSRect(x:-18,y:1,width:7,height:3.5),fill: NSColor(srgbRed:0.98,green:0.67,blue:0.47,alpha:0.8))
            // Two pointed milk teeth stay visible even at rest.
            if idle {
                (AffineTransform(translationByX:1.7,byY:-1.1) as NSAffineTransform).concat()
                (AffineTransform(scaleByX:0.76,byY:0.81) as NSAffineTransform).concat()
            }
            let jawH = 7.8 + mouth * 15.5
            let mouthRect = NSRect(x:10.0,y:3.5-jawH/2,width:21.5+mouth*2,height:jawH)
            let cavity = NSBezierPath(roundedRect:mouthRect,xRadius:6,yRadius:6)
            ink.setFill(); cavity.fill()
            mintDark.setStroke(); cavity.lineWidth=1.35; cavity.stroke()
            NSGraphicsContext.saveGraphicsState()
            cavity.addClip()
            oval(NSRect(x:13,y:mouthRect.maxY-1.3-mouth*3.6,width:11,height:6),fill:NSColor(srgbRed:0.98,green:0.54,blue:0.44,alpha:1))
            inMouth?()
            func fang(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ w: CGFloat) {
                let tooth=NSBezierPath()
                tooth.move(to:NSPoint(x:x-w/2,y:y))
                tooth.line(to:NSPoint(x:x+0.4,y:y+h))
                tooth.line(to:NSPoint(x:x+w/2,y:y))
                tooth.close()
                NSColor(srgbRed:1,green:0.99,blue:0.91,alpha:1).setFill()
                tooth.fill()
            }
            fang(16.5,mouthRect.minY-0.3,4.8+mouth*2.3,5.2)
            fang(25.1,mouthRect.minY-0.3,5.5+mouth*2.6,5.5)
            if mouth > 0.32 { fang(26.6,mouthRect.maxY+0.3,-4.2,4.8) }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// `out` runs from 0 (tucked behind the notch) to 1 (hanging). Without a body only his paws show.
    private func perch(_ x: CGFloat, _ clock: Double, _ active: Bool, out: Double = 1, swing: Double = 0, body: Bool = true) {
        guard out > 0 else { return }
        let bob = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : sin(clock * 2.2) * 0.8
        // A pair of paws gripping the lower edge of the camera housing.
        roundRect(CGRect(x: x - 38, y: -11 - 18 * (1 - min(1, out)), width: 76, height: 18), 8, fill: .black)
        if body {
            translated(CGPoint(x: x, y: (active ? 11.2 : 8.7) + bob - 56 * (1 - out)), rotation: .pi + swing) {
                let pose = MascotPose(phase: .idle, y: -13, mouth: isDragTarget ? 0.97 : (active ? 0.38 : 0.10), squash: max(-0.1, min(0.1, (1 - out) * 0.25)))
                drawMascot(pose: pose, now: clock, look: active ? CGPoint(x: x - pointer.x, y: 11 - pointer.y) : CGPoint(x: 0, y: -50))
            }
        }
        for direction in [-1.0, 1.0] {
            let dx = x + direction * 31, dy = -16 * (1 - min(1, out))
            roundRect(CGRect(x: dx - 6, y: dy - 3, width: 12, height: 13), 5, fill: mint, stroke: mintDark, lineWidth: 0.9)
            for i in [-2.0, 2.0] { line(CGPoint(x: dx + i, y: dy + 7), CGPoint(x: dx + i, y: dy + 9), color: mintDark, width: 0.85) }
        }
    }

    // MARK: The link

    struct Letter { var text: NSAttributedString; var size: CGSize; var middle: Double }

    private static func letters(_ display: String) -> [Letter] {
        // The site reads first, the rest of the address is quieter.
        let site = display.firstIndex(of: "/") ?? display.endIndex
        var x = 13.0
        return display.indices.map { i in
            let font = NSFont.systemFont(ofSize: 13, weight: i < site ? .semibold : .regular)
            let text = NSAttributedString(string: String(display[i]), attributes: [.font: font, .foregroundColor: ink.withAlphaComponent(i < site ? 1 : 0.62)])
            let size = text.size()
            defer { x += size.width }
            return Letter(text: text, size: size, middle: x + size.width / 2)
        }
    }
    private static func length(_ letters: [Letter]) -> Double { (letters.last.map { $0.middle + $0.size.width / 2 } ?? 40) + 13 }

    private func drawStrip(_ strip: [Slurp.Bit], _ meal: Slurp, _ t: Double) {
        guard strip.count > 2 else { return }
        let shape = NSBezierPath()
        func edge(_ bit: Slurp.Bit, _ side: Double) -> CGPoint { CGPoint(x: bit.point.x - sin(bit.angle) * bit.half * side, y: bit.point.y + cos(bit.angle) * bit.half * side) }
        shape.move(to: edge(strip[0], 1))
        for bit in strip.dropFirst() { shape.line(to: edge(bit, 1)) }
        for bit in strip.reversed() { shape.line(to: edge(bit, -1)) }
        shape.close()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22); shadow.shadowBlurRadius = 7; shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        NSColor(white: 0.995, alpha: 1).setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.14).setStroke(); shape.lineWidth = 0.8; shape.stroke()

        let gone = meal.eaten(at: t)
        for letter in letters {
            // The text always reads left to right, whichever end he bites.
            let d = (meal.sign > 0 ? letter.middle : meal.length - letter.middle) - gone
            guard d >= 0, Int(d) < strip.count else { continue }
            let bit = strip[Int(d)], scale = bit.half / (Slurp.height / 2)
            guard scale > 0.2 else { continue }
            translated(bit.point, rotation: bit.angle, scaleX: scale, scaleY: scale) {
                letter.text.draw(at: CGPoint(x: -letter.size.width / 2, y: -letter.size.height / 2))
            }
        }
    }

    /// A few drops as the end of the strip snaps in.
    private func drawDrops(_ meal: Slurp, _ t: Double) {
        let age = t - meal.eatenAt + 0.03
        guard !meal.reduced, age > 0, age < 0.42 else { return }
        let from = meal.body(at: meal.eatenAt)
        for (i, throwing) in [(70.0, -120.0), (120, -60), (95, 20), (40, -165)].enumerated() {
            let size = (i % 2 == 0 ? 5.0 : 3.5) * (1 - pow(age / 0.42, 2))
            oval(NSRect(x: from.x + meal.sign * (32 + throwing.0 * age) - size / 2, y: from.y + 3 + throwing.1 * age + 420 * age * age - size / 2, width: size, height: size), fill: i == 1 ? amber : mint, stroke: mintDark, lineWidth: 0.6)
        }
    }

    private func drawMeal(_ meal: Slurp, _ t: Double, _ clock: Double) {
        let p = meal.body(at: t), strip = meal.strip(at: t)
        if meal.reduced {
            perch(meal.home.x, clock, true)
            NSGraphicsContext.current?.cgContext.setAlpha(1 - Motion.ease((t - meal.caught) / (meal.eatenAt - meal.caught)))
            drawStrip(meal.strip(at: 0), meal, 0)
            NSGraphicsContext.current?.cgContext.setAlpha(1)
            return
        }
        let launch = Motion.ease((t / meal.caught - 0.025) / 0.19)
        let tuck = Motion.ease(((t - meal.gulped) / (meal.end - meal.gulped) - 0.73) / 0.27)
        let away = launch * (1 - tuck)
        perch(meal.home.x, clock, true, out: 1 - away, body: false)
        drawStrip(strip, meal, t)
        drawDrops(meal, t)

        let returning = t > meal.gulped + 0.1
        let side = away < 0.25 ? 1 : (returning ? (p.x > meal.home.x ? -1 : 1) : meal.sign)
        if t < meal.caught || returning {
            let past = meal.body(at: max(0, t - 0.048))
            let speed = hypot(p.x - past.x, p.y - past.y)
            if speed > 5 {
                translated(p, rotation: atan2(p.y - past.y, p.x - past.x)) {
                    for j in -1...1 {
                        let y = CGFloat(j) * 8, length = min(31, speed * 0.78) * (j == 0 ? 1 : 0.58)
                        line(CGPoint(x: -28, y: y), CGPoint(x: -28 - length, y: y), color: mint.withAlphaComponent(0.72 * away), width: 2.5)
                    }
                }
            }
        }
        let scale = (1 - 0.08 * sin(.pi * away)) * meal.swell(at: t)
        let context = NSGraphicsContext.current!.cgContext
        let screen = context.ctm
        var pose = meal.pose(at: t)
        if away < 0.2 { pose.phase = .idle }
        pose.y = -13
        translated(p, rotation: (1 - away) * .pi * side, scaleX: side * scale, scaleY: scale) {
            drawMascot(pose: pose, now: clock, look: CGPoint(x: 55, y: 0)) {
                // The strip again, clipped to his mouth, so it goes in behind his teeth.
                guard t > meal.caught - 0.1 else { return }
                context.concatenate(context.ctm.inverted())
                context.concatenate(screen)
                context.saveGState()
                self.drawStrip(strip, meal, t)
                context.restoreGState()
                // It fades into the dark of his throat.
                let mouth = CGPoint(x: p.x + meal.sign * 12 * scale, y: p.y)
                let shade = CGGradient(colorsSpace: nil, colors: [ink.cgColor, ink.withAlphaComponent(0).cgColor] as CFArray, locations: [0.15, 1])!
                context.drawLinearGradient(shade, start: mouth, end: CGPoint(x: mouth.x + meal.sign * 19 * scale, y: p.y), options: .drawsBeforeStartLocation)
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let now = CACurrentMediaTime()
        let clock = now - start
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        if let meal { return drawMeal(meal, frozen ?? now - animationStarted, clock) }
        let (out, swing) = hang(frozen ?? now)
        perch(topX, clock, isHovering || isDragTarget || isAttentive, out: out, swing: swing)
        if !isOut, visiting == nil {
            // Only the tip of his antenna stays, as the way to get him back.
            let drop = Motion.ease((1 - out - 0.6) / 0.4)
            line(CGPoint(x: topX, y: -4), CGPoint(x: topX, y: 9 * drop - 4), color: mintDark, width: 3.2)
            oval(NSRect(x: topX - 5, y: -11 + 13 * drop, width: 10, height: 10), fill: amber, stroke: ink, lineWidth: 0.8)
        }
        if let label {
            let x = topX + (isOut ? 27 : 12)
            pill(label, NSRect(x: x, y: isOut ? 16 : 1, width: labelWidth, height: 21), lit: isHovering && words == nil && !isDragTarget && pointer.x > x)
        }
        if showsHide { pill(wantsHidden ? "Stay" : "Hide", hideRect, lit: hideRect.contains(pointer)) }
    }
}
