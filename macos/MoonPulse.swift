// Build on the target Mac: swiftc -O macos/MoonPulse.swift -o config/bin/moon-pulse
// stdin consists of “running pending done” lines. EOF ends the application.
import AppKit

private enum Mood { case running, waiting, done }

private final class Sprite: NSView {
    override var isFlipped: Bool { true }
    var mood = Mood.running
    var frameIndex = 0

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        NSGraphicsContext.current?.shouldAntialias = false
        func block(_ color: Int, _ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1) {
            NSColor(srgbRed: CGFloat(color >> 16) / 255,
                    green: CGFloat((color >> 8) & 255) / 255,
                    blue: CGFloat(color & 255) / 255, alpha: 1).setFill()
            NSRect(x: x * 2, y: y * 2, width: w * 2, height: h * 2).fill()
        }
        let ink = 0x211f32, white = 0xf9f4ff
        let tint = mood == .running ? 0x9adfde : mood == .waiting ? 0xffc978 : 0xa4efb9
        let shadow = mood == .running ? 0x887bc3 : mood == .waiting ? 0xcb7667 : 0x519692
        let f = frameIndex % 8
        let y = (2...4).contains(f) ? 4 : 5
        // Floating chassis, antenna and feet
        block(ink, 3, y-1, 10, 11)
        block(ink, 0, y+2, 16, 5)
        block(ink, 2, y, 12, 9)
        block(shadow, 1, y+3, 14, 3)
        block(shadow, 4, y+8, 2)
        block(shadow, 10, y+8, 2)
        block(tint, 7, y-2, 2, 2)
        block(f < 4 ? 0xff9caa : white, 7, y-3, 2, 2)
        block(tint, 4, y, 8)
        block(tint, 3, y+1, 10, 6)
        block(shadow, 4, y+7, 8)
        block(white, 4, y, 3)
        block(ink, 4, y+1, 8, 6)
        switch mood {
        case .running:
            let x = [5,5,6,6,6,6,5,5][f]
            block(tint, x, y+3, 2, f == 7 ? 1 : 2)
            block(tint, x+3, y+3, 2, f == 7 ? 1 : 2)
            block(white, 4+f, y+7)
        case .waiting:
            block(tint, 7, y+1, 2, 3)
            block(tint, 7, y+5, 2)
            if f < 4 { block(tint, 1, y-1, 1, 2); block(tint, 14, y-1, 1, 2) }
        case .done:
            for (dx, dy) in [(5,3),(6,4),(7,5),(8,4),(9,3),(10,2)] {
                block(tint, dx, y+dy, 1, 2)
            }
            let x = f < 4 ? 1 : 14
            block(white, x-1, y-1, 3)
            block(white, x, y-2, 1, 3)
        }
    }
}

private final class Pulse: NSObject, NSApplicationDelegate {
    private let sprite = Sprite(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: sprite.bounds, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.contentView = sprite
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        p.level = .popUpMenu
        return p
    }()
    private var timer: Timer?
    private var active = false
    private var finish: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        DispatchQueue.global(qos: .utility).async {
            while let line = readLine() {
                let v = line.split(separator: " ").compactMap { Int($0) }
                guard v.count == 3 else { continue }
                DispatchQueue.main.async { self.update(v[0], v[1], v[2] != 0) }
            }
            DispatchQueue.main.async { exit(0) }
        }
    }

    private func update(_ running: Int, _ pending: Int, _ done: Bool) {
        finish?.invalidate()
        if pending > 0 { sprite.mood = .waiting }
        else if done {
            sprite.mood = .done
            finish = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in
                if running > 0 { self.update(running, 0, false) }
                else { exit(0) }
            }
        } else if running > 0 { sprite.mood = .running }
        else { exit(0) }
        active = true
        sprite.frameIndex = 0
        place()
    }

    func applicationDidChangeScreenParameters(_ note: Notification) { if active { place() } }
    private func place() {
        timer?.invalidate()
        // Keep the music island and the status group clear. Stay hidden in clamshell mode.
        guard let screen = NSScreen.screens.first(where: {
            guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                else { return false }
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        }), screen.frame.width >= 1248 else {
            panel.orderOut(nil)
            return
        }
        let frame = screen.frame
        panel.setFrameOrigin(NSPoint(x: floor(frame.midX) + 184, y: frame.maxY - 36))
        panel.orderFrontRegardless()
        sprite.needsDisplay = true
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { _ in
                self.sprite.frameIndex = (self.sprite.frameIndex + 1) % 8
                self.sprite.needsDisplay = true
            }
            timer?.tolerance = 0.04
        }
    }
}

private let app = NSApplication.shared
private let pulse = Pulse()
app.setActivationPolicy(.accessory)
app.delegate = pulse
app.run()
