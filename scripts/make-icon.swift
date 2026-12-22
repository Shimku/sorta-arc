// Draws the app icon: Arc's mark, redrawn, gone to heaven. Eight takes; the number picks one. 8 (Ascending) ships.
//   swift scripts/make-icon.swift build/AppIcon.iconset [1-8]
//   iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
import CoreGraphics
import Foundation
import ImageIO

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]? = nil) -> CGGradient { CGGradient(colorsSpace: srgb, colors: colors as CFArray, locations: locs)! }
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)

// MARK: The A (redrawn: a rounded A, a swoosh across it, a dark foot, a sticker outline)

struct AStyle {
    var coral = rgb(0xFA5B74)
    var navy = rgb(0x1E0F84)
    var blueLeft = rgb(0x2448DB)
    var pinkRight = rgb(0xFF8E94, 0.82)
    var outline: CGColor? = rgb(0xFFFFFF)
    var outlineShadow: CGColor? = rgb(0x000000, 0.18)
    var glow: CGColor? = nil
}

let leftFoot = CGPoint(x: 322, y: 338), apex = CGPoint(x: 510, y: 722), rightFoot = CGPoint(x: 660, y: 338)
let legWidth: CGFloat = 118, swooshWidth: CGFloat = 112

func aPath() -> CGPath {
    let p = CGMutablePath(); p.move(to: leftFoot); p.addLine(to: apex); p.addLine(to: rightFoot); return p
}
func footPath() -> CGPath {
    let p = CGMutablePath(); p.move(to: leftFoot); p.addLine(to: CGPoint(x: 377, y: 451)); return p
}
func swooshPath() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 250, y: 560))
    p.addCurve(to: CGPoint(x: 772, y: 652), control1: CGPoint(x: 320, y: 400), control2: CGPoint(x: 662, y: 380))
    return p
}
func stroked(_ path: CGPath, _ width: CGFloat) -> CGPath {
    path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
}

func drawA(_ ctx: CGContext, scale: CGFloat = 1, dx: CGFloat = 0, dy: CGFloat = 0, style: AStyle = AStyle()) {
    ctx.saveGState()
    ctx.translateBy(x: 512 + dx, y: 512 + dy)
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -512, y: -530)

    if let outline = style.outline {
        ctx.saveGState()
        if let glow = style.glow { ctx.setShadow(offset: .zero, blur: 50, color: glow) }
        else if let shadow = style.outlineShadow { ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: shadow) }
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(outline)
        for path in [stroked(aPath(), legWidth + 44), stroked(swooshPath(), swooshWidth + 44)] { ctx.addPath(path); ctx.fillPath() }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    ctx.saveGState()
    if style.outline == nil, let glow = style.glow { ctx.setShadow(offset: .zero, blur: 50, color: glow) }
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(stroked(aPath(), legWidth)); ctx.setFillColor(style.coral); ctx.fillPath()
    ctx.addPath(stroked(footPath(), legWidth)); ctx.setFillColor(style.navy); ctx.fillPath()
    ctx.saveGState()
    ctx.addPath(stroked(swooshPath(), swooshWidth)); ctx.clip()
    ctx.drawLinearGradient(gradient([style.blueLeft, style.blueLeft, style.pinkRight, style.pinkRight], [0, 0.555, 0.585, 1]),
                           start: CGPoint(x: 190, y: 0), end: CGPoint(x: 830, y: 0), options: [])
    ctx.restoreGState()
    ctx.endTransparencyLayer()
    ctx.restoreGState()
    ctx.restoreGState()
}

// MARK: Heaven bits

func background(_ ctx: CGContext, _ top: UInt32, _ bottom: UInt32, extra: ((CGContext) -> Void)? = nil) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0.22))
    ctx.addPath(tile); ctx.setFillColor(rgb(bottom)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(top), rgb(bottom)]), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    extra?(ctx)
    ctx.restoreGState()
}

func halo(_ ctx: CGContext, y: CGFloat, w: CGFloat = 250, h: CGFloat = 68, line: CGFloat = 22, color: UInt32 = 0xFFCF3F) {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30, color: rgb(color, 0.9))
    ctx.setStrokeColor(rgb(color)); ctx.setLineWidth(line)
    ctx.strokeEllipse(in: CGRect(x: 512 - w / 2, y: y - h / 2, width: w, height: h))
    ctx.restoreGState()
    ctx.setStrokeColor(rgb(0xFFF4C2, 0.9)); ctx.setLineWidth(line * 0.28)
    ctx.strokeEllipse(in: CGRect(x: 512 - w / 2, y: y - h / 2 + line * 0.18, width: w, height: h))
}

func clouds(_ ctx: CGContext, y: CGFloat, alpha: CGFloat = 0.97) {
    let puffs: [(CGFloat, CGFloat, CGFloat)] = [(120, y, 110), (250, y + 35, 105), (380, y - 10, 120), (520, y + 40, 115), (660, y - 5, 120), (790, y + 30, 110), (910, y, 115),
                                                (190, y - 85, 105), (460, y - 95, 115), (740, y - 90, 110)]
    ctx.setFillColor(rgb(0xFFFFFF, alpha))
    for (x, cy, r) in puffs { ctx.fillEllipse(in: CGRect(x: x - r, y: cy - r, width: r * 2, height: r * 2)) }
}

func wing(_ ctx: CGContext, side: CGFloat, root: CGPoint, size: CGFloat = 1, color: UInt32 = 0xFFFFFF, shade: UInt32 = 0x7A86B8) {
    let feathers: [(len: CGFloat, angle: CGFloat, width: CGFloat)] = [(240, 1.0, 66), (262, 0.68, 70), (258, 0.36, 68), (228, 0.06, 62), (186, -0.24, 56)]
    for f in feathers {
        ctx.saveGState()
        ctx.translateBy(x: root.x, y: root.y)
        ctx.rotate(by: side > 0 ? f.angle : .pi - f.angle)
        ctx.scaleBy(x: size, y: size)
        let p = CGMutablePath()
        p.move(to: .zero)
        p.addCurve(to: CGPoint(x: f.len, y: 0), control1: CGPoint(x: f.len * 0.3, y: f.width), control2: CGPoint(x: f.len * 0.85, y: f.width * 0.7))
        p.addCurve(to: .zero, control1: CGPoint(x: f.len * 0.85, y: -f.width * 0.25), control2: CGPoint(x: f.len * 0.3, y: -f.width * 0.35))
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: rgb(shade, 0.35))
        ctx.addPath(p); ctx.setFillColor(rgb(color)); ctx.fillPath()
        ctx.restoreGState()
    }
}

func stars(_ ctx: CGContext, count: Int = 70) {
    var seed: UInt64 = 42
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    for _ in 0..<count {
        let r = 2 + rnd() * 5
        ctx.setFillColor(rgb(0xFFFFFF, 0.35 + rnd() * 0.6))
        ctx.fillEllipse(in: CGRect(x: 100 + rnd() * 824, y: 100 + rnd() * 824, width: r, height: r))
    }
}

// Where the halo sits for a given A scale/offset: just above the apex.
func haloY(scale: CGFloat, dy: CGFloat) -> CGFloat { 512 + dy + (722 - 530) * scale + 59 * scale + 62 }

// MARK: Variants

func v1(_ c: CGContext) { // closest to Arc: white tile, halo
    background(c, 0xFFFFFF, 0xF3F3F6)
    drawA(c, scale: 0.84, dy: -50)
    halo(c, y: haloY(scale: 0.84, dy: -50))
}
func v2(_ c: CGContext) { // wings
    background(c, 0xEAF1FF, 0xFFFFFF)
    wing(c, side: -1, root: CGPoint(x: 400, y: 520), size: 0.92); wing(c, side: 1, root: CGPoint(x: 624, y: 520), size: 0.92)
    drawA(c, scale: 0.7, dy: -60)
    halo(c, y: haloY(scale: 0.7, dy: -60), w: 220, h: 60, line: 20)
}
func v3(_ c: CGContext) { // on clouds
    background(c, 0x8CCBFF, 0xE4F3FF) { c in clouds(c, y: 190) }
    drawA(c, scale: 0.78, dy: -20)
    halo(c, y: haloY(scale: 0.78, dy: -20))
}
func v4(_ c: CGContext) { // ghost: the A gone pale and see-through
    background(c, 0xA9C8FF, 0xEAF1FF) { c in clouds(c, y: 170, alpha: 0.85) }
    var s = AStyle()
    s.coral = rgb(0xFFD3DA); s.navy = rgb(0xB9B4E8); s.blueLeft = rgb(0xC3CFFA); s.pinkRight = rgb(0xFFE3E6, 0.9)
    s.outline = rgb(0xFFFFFF, 0.95); s.glow = rgb(0x8FA8FF, 0.7)
    drawA(c, scale: 0.84, dy: -30, style: s)
    halo(c, y: haloY(scale: 0.84, dy: -30))
}
func v5(_ c: CGContext) { // night
    background(c, 0x161B3A, 0x3A2D66) { c in stars(c) }
    var s = AStyle(); s.glow = rgb(0xB9C8FF, 0.8)
    drawA(c, scale: 0.82, dy: -40, style: s)
    halo(c, y: haloY(scale: 0.82, dy: -40))
}
func v6(_ c: CGContext) { // RIP
    background(c, 0xA9DBFF, 0xEFF8FF) { c in
        let hill = CGMutablePath()
        hill.move(to: CGPoint(x: 80, y: 80)); hill.addLine(to: CGPoint(x: 80, y: 260))
        hill.addQuadCurve(to: CGPoint(x: 944, y: 260), control: CGPoint(x: 512, y: 370))
        hill.addLine(to: CGPoint(x: 944, y: 80)); hill.closeSubpath()
        c.addPath(hill); c.setFillColor(rgb(0x7CC67F)); c.fillPath()
    }
    let stone = CGMutablePath()
    stone.move(to: CGPoint(x: 315, y: 280)); stone.addLine(to: CGPoint(x: 315, y: 540))
    stone.addArc(center: CGPoint(x: 512, y: 540), radius: 197, startAngle: .pi, endAngle: 0, clockwise: true)
    stone.addLine(to: CGPoint(x: 709, y: 280)); stone.closeSubpath()
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x31506B, 0.35))
    c.addPath(stone); c.setFillColor(rgb(0xC9D1DC)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(stone); c.clip()
    c.drawLinearGradient(gradient([rgb(0xEEF1F5), rgb(0xB4BECC)]), start: CGPoint(x: 400, y: 740), end: CGPoint(x: 640, y: 280), options: []); c.restoreGState()
    var s = AStyle(); s.outline = nil
    drawA(c, scale: 0.46, dy: -10, style: s)
    halo(c, y: 820, w: 230, h: 62, line: 20)
}
func v7(_ c: CGContext) { // memorial: black and white, only the halo in colour
    background(c, 0xFFFFFF, 0xEDEDF0)
    var s = AStyle()
    s.coral = rgb(0x8E8E93); s.navy = rgb(0x2C2C2E); s.blueLeft = rgb(0x48484A); s.pinkRight = rgb(0xAEAEB2, 0.85)
    drawA(c, scale: 0.84, dy: -50, style: s)
    halo(c, y: haloY(scale: 0.84, dy: -50))
}
func v8(_ c: CGContext) { // ascending: light from above
    background(c, 0xFFF4D6, 0xBFD9FF) { c in
        let beam = CGMutablePath()
        beam.move(to: CGPoint(x: 400, y: 940)); beam.addLine(to: CGPoint(x: 624, y: 940))
        beam.addLine(to: CGPoint(x: 860, y: 90)); beam.addLine(to: CGPoint(x: 164, y: 90)); beam.closeSubpath()
        c.saveGState(); c.addPath(beam); c.clip()
        c.drawLinearGradient(gradient([rgb(0xFFFFFF, 0.85), rgb(0xFFFFFF, 0)]), start: CGPoint(x: 512, y: 940), end: CGPoint(x: 512, y: 200), options: [])
        c.restoreGState()
        clouds(c, y: 150, alpha: 0.9)
    }
    drawA(c, scale: 0.78, dy: 0)
    halo(c, y: haloY(scale: 0.78, dy: 0))
}

let variants: [(String, (CGContext) -> Void)] = [("1 Halo", v1), ("2 Wings", v2), ("3 Clouds", v3), ("4 Ghost", v4),
                                                 ("5 Night", v5), ("6 RIP", v6), ("7 Memorial", v7), ("8 Ascending", v8)]

func render(_ draw: (CGContext) -> Void, size: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw(ctx)
    return ctx.makeImage()!
}

let args = Array(CommandLine.arguments.dropFirst())
let dir = URL(fileURLWithPath: args.first ?? "AppIcon.iconset", isDirectory: true)
let choice = max(1, min(variants.count, Int(args.dropFirst().first ?? "8") ?? 8))
let draw = variants[choice - 1].1
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, render(draw, size: points * scale), nil)
    CGImageDestinationFinalize(dest)
}
print("Drew \(variants[choice - 1].0) into \(dir.path)")
