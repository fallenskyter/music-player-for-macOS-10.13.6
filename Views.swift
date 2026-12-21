import Cocoa
import AVFoundation
import QuartzCore

func mono(_ size: CGFloat, _ bold: Bool) -> NSFont {
    return NSFont(name: "Monaco", size: size) ?? NSFont.userFixedPitchFont(ofSize: size)!
}
func gray(_ w: CGFloat, _ a: CGFloat = 1) -> NSColor { return NSColor(calibratedWhite: w, alpha: a) }
func circle(_ c: CGPoint, _ r: CGFloat) -> NSBezierPath {
    return NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
}

struct Meta {
    var title: String, artist: String
    var thumb: NSImage?, cover: NSImage?

    static func load(_ url: URL, fallback: Meta) -> Meta {
        var m = fallback
        for item in AVURLAsset(url: url).commonMetadata {
            if item.commonKey == .commonKeyTitle, let v = item.stringValue { m.title = v }
            if item.commonKey == .commonKeyArtist, let v = item.stringValue { m.artist = v }
            if item.commonKey == .commonKeyArtwork, let d = item.dataValue, let img = NSImage(data: d) {
                m.thumb = scaled(img, 80)
                m.cover = scaled(img, 300)
            }
        }
        return m
    }
    static func scaled(_ image: NSImage, _ side: Int) -> NSImage? {
        guard let src = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage().map { NSImage(cgImage: $0, size: NSSize(width: side, height: side)) }
    }
}

class SilverButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        let down = cell?.isHighlighted ?? false
        NSGradient(starting: gray(down ? 0.6 : 0.98), ending: gray(down ? 0.8 : 0.68))?.draw(in: path, angle: isFlipped ? 90 : -90)
        gray(0.42).setStroke()
        path.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: mono(12, true), .foregroundColor: NSColor.black]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}

class PixelTitle: NSView {
    // 5x7 bitmap rows, only the letters of the app name.
    let glyphs: [Character: [UInt8]] = [
        "R": [30,17,17,30,20,18,17], "E": [31,16,16,30,16,16,31], "T": [31,4,4,4,4,4,4],
        "O": [14,17,17,17,17,17,14], "W": [17,17,17,21,21,27,17], "A": [14,17,17,31,17,17,17],
        "V": [17,17,17,17,17,10,4], "P": [30,17,17,30,16,16,16], "L": [16,16,16,16,16,16,31],
        "Y": [17,17,10,4,4,4,4], "F": [31,16,16,30,16,16,16],
        "N": [17,25,21,19,17,17,17]]
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        let p: CGFloat = 3.5
        for (n, ch) in "FALLEN PLAYER".enumerated() {
            guard let rows = glyphs[ch] else { continue }
            for (y, bits) in rows.enumerated() {
                for x in 0..<5 where bits & UInt8(16 >> x) != 0 {
                    NSRect(x: CGFloat(n * 6 + x) * p, y: CGFloat(6 - y) * p, width: p, height: p).fill()
                }
            }
        }
    }
}

// Platter is drawn once; only the disc layer rotates (GPU), the tonearm stays still.
class VinylView: NSView {
    let disc = CALayer()
    let arm = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let r = min(bounds.width, bounds.height) * 0.43
        let side = r * 2
        disc.frame = CGRect(x: c.x - r, y: c.y - r, width: side, height: side)
        disc.contents = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let m = CGPoint(x: r, y: r)
            gray(0.05).setFill(); circle(m, r).fill()
            for i in 0..<28 {
                gray(0.16 + CGFloat(i % 3) * 0.04).setStroke()
                circle(m, r * (0.38 + CGFloat(i) * 0.021)).stroke()
            }
            for start in [CGFloat(30), 210] {
                let glint = NSBezierPath()
                glint.appendArc(withCenter: m, radius: r * 0.68, startAngle: start, endAngle: start + 35)
                glint.lineWidth = r * 0.56
                gray(1, 0.07).setStroke(); glint.stroke()
            }
            gray(0.8).setFill(); circle(m, r * 0.3).fill()
            gray(0.3).setFill()
            NSRect(x: r - 18, y: r + 20, width: 36, height: 5).fill()
            circle(m, 4).fill()
            return true
        }
        arm.frame = bounds
        arm.contents = NSImage(size: bounds.size, flipped: false) { b in
            let path = NSBezierPath()
            path.move(to: CGPoint(x: b.maxX - 30, y: b.maxY - 45))
            path.line(to: CGPoint(x: b.maxX - 45, y: c.y))
            path.line(to: CGPoint(x: c.x + r * 0.7, y: c.y - r * 0.5))
            path.lineCapStyle = .round
            path.lineWidth = 8; gray(0.4).setStroke(); path.stroke()
            path.lineWidth = 4; gray(0.85).setStroke(); path.stroke()
            gray(0.4).setFill(); circle(CGPoint(x: b.maxX - 30, y: b.maxY - 45), 16).fill()
            gray(0.8).setFill(); circle(CGPoint(x: b.maxX - 30, y: b.maxY - 45), 7).fill()
            return true
        }
        layer?.addSublayer(disc)
        layer?.addSublayer(arm)
        reset()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        disc.removeAllAnimations()
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = 0
        a.toValue = -Double.pi * 2
        a.duration = 1.8
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        disc.speed = 0
        disc.timeOffset = 0
        disc.beginTime = 0
        disc.add(a, forKey: "spin")
    }
    func setSpinning(_ on: Bool) {
        if on && disc.speed == 0 {
            let at = disc.timeOffset
            disc.speed = 1
            disc.timeOffset = 0
            disc.beginTime = 0
            disc.beginTime = disc.convertTime(CACurrentMediaTime(), from: nil) - at
        } else if !on && disc.speed != 0 {
            let at = disc.convertTime(CACurrentMediaTime(), from: nil)
            disc.speed = 0
            disc.timeOffset = at
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let r = min(bounds.width, bounds.height) * 0.43 + 14
        NSGradient(starting: gray(0.92), ending: gray(0.52))?.draw(in: circle(c, r), angle: -60)
    }
}

// 24 Goertzel filters on 1024 samples: real analysis, very cheap.
enum Spectrum {
    static func levels(_ buffer: AVAudioPCMBuffer) -> [CGFloat] {
        guard let data = buffer.floatChannelData?[0] else { return [] }
        let n = min(1024, Int(buffer.frameLength))
        guard n > 0 else { return [] }
        let rate = buffer.format.sampleRate
        return (0..<24).map { band -> CGFloat in
            let f = 60 * pow(2.0, Double(band) / 3)
            let k = Float(2 * cos(2 * Double.pi * f / rate))
            var a: Float = 0, b: Float = 0
            for i in 0..<n { let v = data[i] + k * a - b; b = a; a = v }
            let amp = sqrt(max(0, a * a + b * b - k * a * b)) * 2 / Float(n)
            return CGFloat(max(0, min(1, (20 * log10(amp + 0.000001) + 60) / 54)))
        }
    }
}

class SpectrumView: NSView {
    var target = [CGFloat](repeating: 0, count: 24)
    var shown = [CGFloat](repeating: 0, count: 24)
    func feed(_ values: [CGFloat]) { if values.count == 24 { target = values } }
    func tick(_ playing: Bool) {
        var changed = false
        for i in 0..<24 {
            let next = max(playing ? target[i] : 0, shown[i] - 0.07)
            if next != shown[i] { shown[i] = next; changed = true }
        }
        if changed { needsDisplay = true }
    }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width / 24
        gray(0.12).setFill()
        for i in 0..<24 {
            let blocks = max(1, Int(shown[i] * 8))
            for j in 0..<blocks {
                NSRect(x: CGFloat(i) * w, y: CGFloat(j) * 5, width: w - 4, height: 4).fill()
            }
        }
    }
}
