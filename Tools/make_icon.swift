import AppKit

func drawIcon(size: CGFloat) {
    let full = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.055
    let base = full.insetBy(dx: inset, dy: inset)
    let radius = size * 0.225
    let rounded = NSBezierPath(roundedRect: base, xRadius: radius, yRadius: radius)

    NSGraphicsContext.saveGraphicsState()
    rounded.addClip()
    let gradient = NSGradient(colors: [
        NSColor(red: 0.13, green: 0.80, blue: 0.73, alpha: 1),
        NSColor(red: 0.07, green: 0.47, blue: 0.93, alpha: 1)
    ])!
    gradient.draw(in: base, angle: -48)

    let shine = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.22),
        NSColor.white.withAlphaComponent(0.0)
    ])!
    let shineRect = NSRect(x: base.minX, y: base.midY, width: base.width, height: base.height / 2)
    shine.draw(in: shineRect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    let border = NSBezierPath(roundedRect: base, xRadius: radius, yRadius: radius)
    border.lineWidth = max(size * 0.008, 1)
    NSColor.black.withAlphaComponent(0.10).setStroke()
    border.stroke()

    let heights: [CGFloat] = [0.15, 0.27, 0.42, 0.56, 0.42, 0.27, 0.15]
    let barWidth = size * 0.062
    let gap = size * 0.045
    let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
    var x = (size - totalWidth) / 2
    let centerY = size * 0.52

    for height in heights {
        let barHeight = size * height
        let rect = NSRect(x: x, y: centerY - barHeight / 2, width: barWidth, height: barHeight)
        let bar = NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2)
        NSColor.white.withAlphaComponent(0.97).setFill()
        bar.fill()
        x += barWidth + gap
    }
}

func pngData(size: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    drawIcon(size: CGFloat(size))
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let iconsetURL = outputURL.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")

try? FileManager.default.removeItem(at: iconsetURL)
try! FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let entries: [(Int, String)] = [
    (16, "icon_16x16"),
    (32, "icon_16x16@2x"),
    (32, "icon_32x32"),
    (64, "icon_32x32@2x"),
    (128, "icon_128x128"),
    (256, "icon_128x128@2x"),
    (256, "icon_256x256"),
    (512, "icon_256x256@2x"),
    (512, "icon_512x512"),
    (1024, "icon_512x512@2x")
]

for (size, name) in entries {
    guard let data = pngData(size: size) else {
        fatalError("PNG 생성 실패: \(name)")
    }
    try! data.write(to: iconsetURL.appendingPathComponent("\(name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try! iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fatalError("iconutil 실패")
}
try? FileManager.default.removeItem(at: iconsetURL)
print("아이콘 생성 완료: \(outputURL.path)")
