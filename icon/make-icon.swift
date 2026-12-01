// Draws the 1024×1024 app icon: a checklist on a green rounded square.
// Usage: swift icon/make-icon.swift <output.png>   (icon/make-icon.sh builds the .icns from it)
import AppKit

let size = 1024
let output = CommandLine.arguments.dropFirst().first ?? "AppIcon-1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Background.
let inset: CGFloat = 100
let bg = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
ctx.addPath(CGPath(roundedRect: bg, cornerWidth: 185, cornerHeight: 185, transform: nil))
ctx.setFillColor(color(0x2E9E5B))
ctx.fillPath()

// Paper.
let paper = bg.insetBy(dx: 120, dy: 110)
ctx.addPath(CGPath(roundedRect: paper, cornerWidth: 40, cornerHeight: 40, transform: nil))
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()

// Three rows: box + line; the top one is checked. Border colors echo the app's urgency colors.
let rowColors: [UInt32] = [0x34C759, 0xFFCC00, 0xFF3B30]
for row in 0..<3 {
    let y = paper.maxY - 140 - CGFloat(row) * 165
    let box = CGRect(x: paper.minX + 70, y: y - 50, width: 100, height: 100)
    ctx.setLineWidth(18)
    ctx.setStrokeColor(color(rowColors[row]))
    ctx.addPath(CGPath(roundedRect: box, cornerWidth: 18, cornerHeight: 18, transform: nil))
    ctx.strokePath()
    if row == 0 {
        ctx.setStrokeColor(color(0x1D1D1F))
        ctx.setLineWidth(22)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: CGPoint(x: box.minX + 20, y: box.midY))
        ctx.addLine(to: CGPoint(x: box.minX + 45, y: box.minY + 22))
        ctx.addLine(to: CGPoint(x: box.maxX + 10, y: box.maxY + 15))
        ctx.strokePath()
    }
    ctx.setStrokeColor(color(0xC7C7CC))
    ctx.setLineWidth(28)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: box.maxX + 60, y: y))
    ctx.addLine(to: CGPoint(x: paper.maxX - 70, y: y))
    ctx.strokePath()
}

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
